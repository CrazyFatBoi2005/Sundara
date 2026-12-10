# FL Studio video preview implementation plan

**Goal** Bring one video into a VST3 window and follow the FL Studio Playlist in Song mode, including seeks while stopped.

**Architecture** The audio processor publishes the host position in seconds. The Cocoa editor reads that position and drives a muted AVFoundation preview. The project saves the video reference and its optional timeline offset.

**Tech stack** C++17, Objective-C++, Steinberg VST3 SDK, AppKit and AVFoundation.

- [x] Build an Apple Silicon VST3 and validate its audio pass-through and saved state with the SDK validator.
- [x] Generate a 30 fps test clip with a unique frame number and exact timestamp burned into every frame.
- [ ] Load the clip in FL Studio. Test two stopped seeks in opposite directions, playback, and a loop restart. Compare the image against the project time and capture evidence.
- [x] Document the tested version, installation procedure, and remaining platform and workflow limitations.
