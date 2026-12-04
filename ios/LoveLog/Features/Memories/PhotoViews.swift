import Nuke
import NukeUI
import SwiftUI

/// A review photo. The storage path is the cache key, so a fresh signed URL doesn't download it again.
enum PhotoRequest {
    /// `maxPixel` decodes a smaller bitmap for lists and grids, so scrolling doesn't hold full photos in memory.
    static func make(_ photo: MemoryPhoto, maxPixel: Float? = nil) -> ImageRequest? {
        photo.url.map { url in
            var userInfo: [ImageRequest.UserInfoKey: Any] = [.imageIdKey: photo.path]
            if let maxPixel { userInfo[.thumbnailKey] = ImageRequest.ThumbnailOptions(maxPixelSize: maxPixel) }
            return ImageRequest(url: url, userInfo: userInfo)
        }
    }
}

struct RemotePhoto: View {
    let photo: MemoryPhoto
    let tint: Color

    var body: some View {
        Color.clear
            .overlay {
                LazyImage(request: PhotoRequest.make(photo, maxPixel: 1200)) { state in
                    if let image = state.image { image.resizable().scaledToFill() } else { tint }
                }
            }
            .clipped()
            .contentShape(Rectangle())
    }
}

/// Full screen, swipe between photos, pinch or double-tap to zoom.
struct PhotoViewer: View {
    let photos: [MemoryPhoto]
    @State var index: Int
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.black.ignoresSafeArea()
            TabView(selection: $index) {
                ForEach(Array(photos.enumerated()), id: \.element.id) { position, photo in
                    ZoomablePhoto(photo: photo).tag(position)
                        .accessibilityLabel("Photo \(position + 1) of \(photos.count)")
                }
            }
            .tabViewStyle(.page(indexDisplayMode: photos.count > 1 ? .automatic : .never))
            .ignoresSafeArea()
            Button { dismiss() } label: {
                Image(systemName: "xmark").font(.headline).foregroundStyle(.white)
                    .frame(width: Hit.minimum, height: Hit.minimum).background(.black.opacity(0.5), in: Circle())
            }
            .padding(Spacing.m)
            .accessibilityLabel("Close")
            .accessibilityIdentifier("photo-viewer-close")
        }
    }
}

private struct ZoomablePhoto: UIViewRepresentable {
    let photo: MemoryPhoto

    func makeUIView(context: Context) -> ZoomingImageView {
        let view = ZoomingImageView()
        if let request = PhotoRequest.make(photo) {
            context.coordinator.task = Task { [weak view] in
                if let image = try? await ImagePipeline.shared.image(for: request) { view?.imageView.image = image }
            }
        }
        return view
    }

    func updateUIView(_ view: ZoomingImageView, context: Context) {}
    static func dismantleUIView(_ view: ZoomingImageView, coordinator: Coordinator) { coordinator.task?.cancel() }
    func makeCoordinator() -> Coordinator { Coordinator() }
    final class Coordinator { var task: Task<Void, Never>? }
}

private final class ZoomingImageView: UIScrollView, UIScrollViewDelegate {
    let imageView = UIImageView()

    init() {
        super.init(frame: .zero)
        delegate = self
        maximumZoomScale = 4
        showsVerticalScrollIndicator = false
        showsHorizontalScrollIndicator = false
        contentInsetAdjustmentBehavior = .never
        imageView.contentMode = .scaleAspectFit
        addSubview(imageView)
        let doubleTap = UITapGestureRecognizer(target: self, action: #selector(toggleZoom))
        doubleTap.numberOfTapsRequired = 2
        addGestureRecognizer(doubleTap)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override func layoutSubviews() {
        super.layoutSubviews()
        if zoomScale == 1 { imageView.frame = bounds; contentSize = bounds.size }
    }

    func viewForZooming(in scrollView: UIScrollView) -> UIView? { imageView }
    @objc private func toggleZoom() { setZoomScale(zoomScale > 1 ? 1 : 2.5, animated: true) }
}
