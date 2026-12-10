# Sundara

Sundara is an open-source VST3 for designing sound to picture in FL Studio.

The first macOS prototype opens a muted reference video and maps its position to the host's timeline. The editor shows the source filename, video timecode, and sync state. Use **Set Start Here** to put frame zero at the current playhead position. **Reset** returns it to project zero. The project stores the video path and offset.

## Build on macOS

Install Xcode 14 or newer and CMake 3.25 or newer. The build fetches a pinned release of the MIT-licensed VST3 SDK. MP4 and MOV playback uses AVFoundation.

```sh
cmake -S . -B build -DCMAKE_BUILD_TYPE=Release -DCMAKE_OSX_DEPLOYMENT_TARGET=12.0
cmake --build build --target Sundara --parallel
codesign --force --sign - build/VST3/Release/Sundara.vst3
```

The plug-in is at `build/VST3/Release/Sundara.vst3`. Copy it to `~/Library/Audio/Plug-Ins/VST3/`. In FL Studio, open **Options → Manage plugins → Find installed plugins**. After the scan, find **Sundara** in **Plugin database → Installed → Effects → VST3** and add it to the Master Mixer Track.

In Song mode, open **Open Video…**, pick an MP4 or MOV, and click or drag the Playlist ruler with playback stopped. If the editor hides when you click the Playlist, detach it via the FL Studio wrapper. Keep the Sundara effect active so the host can pass transport updates to it.

## Reproduce the sync check

Generate a numbered 30 fps test video with FFmpeg and Python 3. Check that the visible frame changes when you move the Playlist cursor forward and backward while stopped. Start playback within the clip and test a loop boundary.

```sh
python3 tools/make-sync-clip.py build/Sundara-Sync-30fps.mp4
cmake --build build --target validator SundaraTransportProbe --parallel
build/bin/Release/validator build/VST3/Release/Sundara.vst3
build/bin/Release/SundaraTransportProbe "$PWD/build/VST3/Release/Sundara.vst3" \
  "$PWD/build/Sundara-Sync-30fps.mp4"
```

The transport probe loads the VST3 in a small test host and sends forward and backward seek positions with playback stopped. It checks the player position and the decoded frame's presentation time with a 1 ms tolerance.

## Verification

The Apple Silicon prototype was scanned and opened in FL Studio 2026.1.3. It decoded and displayed frame zero of the 30 fps sync clip with the host stopped. The Steinberg validator passed all 47 checks. The test host confirmed four stopped seeks with the expected decoded frames. The stopped Playlist seek test in FL Studio remains open.

## Roadmap

- Import the source soundtrack as an editable Audio Clip.
- Replace the source soundtrack with the rendered stereo master. Copy the video stream when the output container supports the source codec.
- Test Windows and additional hosts once the FL Studio preview is stable.

Host reports are welcome. Include your OS, DAW version, video frame rate, and whether you were playing, looping, or seeking while stopped. Use media you can share publicly. [Open an issue](https://github.com/CrazyFatBoi2005/Sundara/issues/new).

## License

Sundara is available under the [MIT License](LICENSE).
