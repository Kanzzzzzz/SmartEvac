# Center photos

Drop your own Janiuay photos in this folder to replace the generated
placeholders on the home screen and in the Centers list.

## Naming

Name each file after the center, lower-cased, with every run of
non-alphanumeric characters replaced by a single `-`, and a `.jpg`
extension. That is the same slug `centerPhotoAsset()` builds in
`lib/presentation/widgets/center_photo.dart`.

| Center name | File name |
|---|---|
| Janiuay Plaza Dome | `janiuay-plaza-dome.jpg` |
| Hernane Barranco Sports Complex | `hernane-barranco-sports-complex.jpg` |
| West Visayas State University - Janiuay Campus | `west-visayas-state-university-janiuay-campus.jpg` |

A center with no file keeps the generated placeholder, so you can add photos
one at a time.

## Before you add them

- **Use photos you own or that are licensed for this use.** No stock images are
  bundled with the app precisely so that no licence is assumed on your behalf.
- **Resize to about 800x450** (16:9) and save as JPEG at quality ~80. Anything
  larger is wasted: the cards are ~320 dp wide, and residents may be on weak
  mobile data.
- Keep the whole folder under a couple of megabytes.

Images are decoded at display size and only built when scrolled into view, so
adding a few does not slow the home screen down.
