# Playback destinations · Build 32

`PlaybackController` owns the single shared `AVPlayer`. `StudioCompositionRoot` coordinates the user's preferred destination with current player route and registered external scenes. The always-visible destination picker labels iPhone, independent external canvas, native AirPlay and reported system mirroring status.

- **iPhone** selects local playback and disables native external playback where the public player property permits.
- **Independent external canvas** selects a registered, non-mirrored external scene. The application continues to own local transport and editing controls.
- **Native AirPlay** opens or prepares the platform route. Audio and video route through AVKit and public system controls.
- **System mirroring** is shown as reported state. The app cannot turn system-owned mirroring into an independent external scene.

Scene connect, disconnect, foreground, route notifications and manual refresh reconcile the route against current scene IDs. A missing external scene does not erase the user's preference or hide recovery controls. The diagnostics include preferred route, AVPlayer route labels and capabilities, independent scene IDs and mirrored IDs.

Automated tests cover mirror transition, connection, reconnection, disconnect, native AirPlay preparation, destination changes and shared-player identity. These tests do not establish behavior with an actual receiver or display. Repeat route switching, PiP, disconnect recovery and foreground restoration on iOS 27.4 hardware.
