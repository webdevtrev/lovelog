# Love Log — design references

Before building or changing a screen, open its PNG in `screens/` and match it. For exact colors, spacing and copy, read the matching file in `src/` (inline styles).

The plan and `docs/data-model.md` win where a mockup differs. Example: the plan's decisions on colors, review gating and archives were made after some screens were drawn.

Out of date since #20: the Memories mockup and the unpair sheet show an archive in Memories. A past couple's dates are now hidden and only reachable through Us → Past relationships.

Mockups show three groups of people:
- **Jordan (rose) & Sam (teal):** a paired couple.
- **Riley (rose):** solo.
- **Riley & Morgan:** a couple where Morgan is on Riley's phone.

Live, editable versions are in the Love Log Design artifact: https://claude.ai/artifact/YGdCnWPaVCd5hXNsfXdyMJ

| Page | Image | Markup | Live page | Screens | Build tasks |
|---|---|---|---|---|---|
| Auth & onboarding | `screens/auth-onboarding.png` | `src/auth-onboarding.html` | [open](https://claude.ai/artifact/YGdCnWPaVCd5hXNsfXdyMJ#page-Auth--amp--Onboarding) | Welcome · Your name · Pick a color · Pair up (optional) · All set | P1.1–P1.3 |
| Pairing states | `screens/pairing.png` | `src/pairing.html` | [open](https://claude.ai/artifact/YGdCnWPaVCd5hXNsfXdyMJ#page-Pairing-States) | Found a match · Request sent · Paired · Share past ideas · Re-pairing · Offline partner joins · Same color on accept | P3.1–P3.4, P3.7, P3.9 |
| Plan (Ideas view) | `screens/plan.png` | `src/plan.html` | [open](https://claude.ai/artifact/YGdCnWPaVCd5hXNsfXdyMJ#page-Ideas-View) | List · Idea detail (planned, completed) · New idea; paired and solo | P2.3–P2.5, P4.4 |
| Review | `screens/review.png` | `src/review.html` | [open](https://claude.ai/artifact/YGdCnWPaVCd5hXNsfXdyMJ#page-Review-View) | Needs review · Empty state · Review form · Hand-off to offline partner · Offline partner's review | P2.7–P2.8, P3.6, P4.2 |
| Memories | `screens/memories.png` | `src/memories.html` | [open](https://claude.ai/artifact/YGdCnWPaVCd5hXNsfXdyMJ#page-Memories-View) | Timeline · Memory detail · Published detail with community stats · Archive | P2.9–P2.10, P3.9, P4.3, P5.1–P5.2 |
| Discover | `screens/discover.png` | `src/discover.html` | [open](https://claude.ai/artifact/YGdCnWPaVCd5hXNsfXdyMJ#page-Discover-View) | Feed · Map · Idea detail · Report or block menu · Report reasons | P5.3–P5.6 |
| Us | `screens/us.png` | `src/us.html` | [open](https://claude.ai/artifact/YGdCnWPaVCd5hXNsfXdyMJ#page-Us-View) | Profile (paired, unpaired) · Unpair confirmation · Outgoing / incoming request · Add partner on this phone · Partner on this phone | P3.1–P3.3, P3.5, P3.8–P3.9, P1.5 |
| Edit profile | `screens/edit-profile.png` | `src/edit-profile.html` | [open](https://claude.ai/artifact/YGdCnWPaVCd5hXNsfXdyMJ#page-Edit-Profile) | Edit profile · Relationship dates | P1.4, P3.8 |
| Design system | `screens/design-system.png` | `src/design-system.html` | [open](https://claude.ai/artifact/YGdCnWPaVCd5hXNsfXdyMJ#page-uploads-love-log-design-system) | Colors, type, spacing, seam ring, idea card, buttons, tab bar | P0.8–P0.9 |

Not drawn yet: widgets, Siri result cards and the admin site. Build those from the design system and the plan's descriptions, or draw them first.

The `src/*.html` files use a small runtime (`support.js`, `ios-frame.jsx`, both included) to draw the phone frames. Read the markup directly; you don't need to run it.
