# App icon source (v94)

`AppIcon-1024.png.b64` is the IG-gradient basket app icon (1024x1024 PNG,
base64 text so it can go through the GitHub snapshot push, which only
accepts UTF-8). CI decodes it into
`RememberBuy/Resources/Assets.xcassets/AppIcon.appiconset/AppIcon-1024.png`
and derives the 256px About-page icon
(`AboutIcon.imageset/AboutIcon.png`) before building — see the
"Decode gradient app icon" step in `.github/workflows/build-ipa.yml`
and the matching step in `codemagic.yaml`. Source artwork: Android
v54.61/v54.62 gradient basket icon.
