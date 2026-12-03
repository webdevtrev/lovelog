import Foundation
import ImageIO
import Testing
import UIKit
import UniformTypeIdentifiers
@testable import LoveLog

/// A JPEG carrying GPS and camera metadata, rotated by its orientation tag.
private func taggedJPEG(width: Int, height: Int, orientation: Int = 1) -> Data {
    let format = UIGraphicsImageRendererFormat()
    format.scale = 1
    let image = UIGraphicsImageRenderer(size: CGSize(width: width, height: height), format: format).image { context in
        UIColor.systemPink.setFill()
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
    }
    let data = NSMutableData()
    let destination = CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil)!
    CGImageDestinationAddImage(destination, image.cgImage!, [
        kCGImagePropertyOrientation: orientation,
        kCGImagePropertyGPSDictionary: [kCGImagePropertyGPSLatitude: 45.5, kCGImagePropertyGPSLatitudeRef: "N"],
        kCGImagePropertyTIFFDictionary: [kCGImagePropertyTIFFModel: "SecretCam"],
    ] as CFDictionary)
    CGImageDestinationFinalize(destination)
    return data as Data
}

private func properties(_ data: Data) -> [CFString: Any] {
    let source = CGImageSourceCreateWithData(data as CFData, nil)!
    return CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any] ?? [:]
}

struct PhotoProcessorTests {
    @Test func largePhotosShrinkTurnUprightAndLoseMetadata() async throws {
        let original = taggedJPEG(width: 4000, height: 3000, orientation: 6)
        #expect(properties(original)[kCGImagePropertyGPSDictionary] != nil)
        let photo = try #require(await PhotoProcessor.process(original))
        #expect(photo.width == 1500 && photo.height == 2000)
        let after = properties(photo.data)
        #expect(after[kCGImagePropertyGPSDictionary] == nil)
        #expect((after[kCGImagePropertyTIFFDictionary] as? [CFString: Any])?[kCGImagePropertyTIFFModel] == nil)
        #expect(photo.data.count < 5_242_880)
    }

    @Test func smallPhotosAreNotEnlargedAndJunkIsRejected() async {
        #expect(await PhotoProcessor.process(taggedJPEG(width: 300, height: 200))?.width == 300)
        #expect(await PhotoProcessor.process(Data("not a picture".utf8)) == nil)
    }
}

@MainActor
struct ComposerRuleTests {
    private let idea = Idea(id: UUID(), creatorId: UUID(), coupleId: nil, title: "t", description: nil, category: nil, placeName: nil,
                            address: nil, location: nil, status: .completed, scheduledAt: nil, completedAt: .now, completedBy: nil,
                            visibility: .shared, sharedAt: nil, sharedBy: nil, originIdeaId: nil, hiddenAt: nil, hiddenReason: nil,
                            createdAt: .now, updatedAt: .now)

    @Test func starsAreRequiredAndSixPhotosIsTheLimit() async {
        let store = ReviewComposerStore(idea: idea)
        #expect(!store.canSave)
        store.rating = 3
        #expect(store.canSave)
        await store.add(Array(repeating: taggedJPEG(width: 40, height: 30), count: 8))
        #expect(store.drafts.count == 6 && store.remainingPhotos == 0)
        store.remove(store.drafts[0].id)
        #expect(store.drafts.count == 5)
    }
}

@MainActor
@Suite(.serialized, .enabled(if: SeedDB.isReachable, "needs `supabase start` with supabase/seed.sql loaded"))
struct ReviewFlowTests {
    private func session(_ handle: String) async throws -> SessionStore {
        let client = Backend.makeClient(authStorage: MemoryAuthStorage())
        try await client.auth.signIn(email: "\(handle)@lovelog.test", password: SeedDB.password)
        let session = SessionStore(client: client)
        await session.restore()
        return session
    }

    private func livedIdea(_ session: SessionStore) async throws -> Idea {
        let created = try await session.apis.ideas.create(NewIdea(creatorId: try #require(session.profile?.id), title: "Review flow test"))
        try await session.apis.ideas.complete(id: created.id)
        return try await session.apis.ideas.idea(id: created.id)
    }

    @Test func aReviewWithAPhotoSavesAndLeavesTheList() async throws {
        let riley = try await session("riley")
        let idea = try await livedIdea(riley)
        let list = ReviewStore()
        await list.refresh(session: riley)
        #expect(list.state.value?.map(\.id).contains(idea.id) == true)

        let composer = ReviewComposerStore(idea: idea)
        composer.rating = 4
        composer.text = "  Lovely.  "
        await composer.add([taggedJPEG(width: 2400, height: 1600)])
        await composer.save(session: riley)
        #expect(composer.isFinished, "\(String(describing: composer.error))")
        let review = try #require(composer.saved)
        #expect(review.body == "Lovely.")
        let photos = try await riley.apis.reviews.photos(reviewIds: [review.id])
        #expect(photos.count == 1 && photos.first?.width == 2000)
        #expect(photos.first?.storagePath.hasPrefix("\(review.authorId.uuidString.lowercased())/\(review.id.uuidString.lowercased())/") == true)

        await list.refresh(session: riley)                          // invalidated by the save: no force needed
        #expect(list.state.value?.map(\.id).contains(idea.id) == false)

        // a second composer for the same date (a lost response, then retry) updates instead of failing
        let again = ReviewComposerStore(idea: idea)
        again.rating = 5
        await again.save(session: riley)
        #expect(again.saved?.id == review.id && again.saved?.rating == 5)
        try await riley.apis.ideas.delete(id: idea.id)
    }

    @Test func samLearnsThatJordanReviewedButNotWhatTheySaid() async throws {
        let sam = try await session("sam")
        let list = ReviewStore()
        await list.refresh(session: sam)
        #expect(list.reviewers?[SeedDB.Idea.pottery] == [SeedDB.Person.jordan])
        let detail = IdeaDetailStore(idea: try await sam.apis.ideas.idea(id: SeedDB.Idea.pottery))
        await detail.load(session: sam)
        #expect(detail.reviewedBy == [SeedDB.Person.jordan] && detail.reviews.value?.isEmpty == true)
    }

    @Test func nothingIsClaimedWhenTheAnswerIsUnknown() {
        #expect(ReviewText.partnerStatus("Sam", reviewed: nil).contains("stays hidden"))
        #expect(ReviewText.partnerStatus("Sam", reviewed: true).hasPrefix("Sam reviewed"))
        #expect(ReviewText.partnerStatus("Sam", reviewed: false) == "Sam hasn't reviewed yet")
    }

    @Test func aRefusedReviewSavesNothing() async throws {
        let riley = try await session("riley")
        let created = try await riley.apis.ideas.create(NewIdea(creatorId: try #require(riley.profile?.id), title: "Not lived yet"))
        let composer = ReviewComposerStore(idea: created)
        composer.rating = 2
        await composer.add([taggedJPEG(width: 40, height: 30)])
        await composer.save(session: riley)
        #expect(composer.saved == nil && composer.error != nil && composer.drafts.first?.status == .waiting)
        try await riley.apis.ideas.delete(id: created.id)
    }
}
