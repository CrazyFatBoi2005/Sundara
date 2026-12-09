# Sundara

Sundara is an open-source VST3 project for designing sound to picture. FL Studio is the first target.

**Status:** Early development. The workflow below describes the planned plugin. There is no installable build yet.

## Planned workflow

1. Open a video in the plugin and drag its extracted audio into the FL Studio Playlist as an editable Audio Clip.
2. Edit the original sound and add Foley, effects, or music in FL Studio. The picture follows the Playlist playhead during playback, loops, and stopped seeks. You hear the DAW mix as you work.
3. Combine the rendered stereo master with the original video. If the output container supports the source codec, copy the video stream without re-encoding it.

The first prototype will measure how FL Studio reports playhead changes, including when the transport is stopped. A local FFmpeg test already extracted the soundtrack from an H.264 MP4 and replaced it with a test WAV while preserving the encoded video stream byte for byte. The FL Studio integration is still pending.

## Contributing

Host reports are welcome. If you use FL Studio for sound design, share your OS, FL Studio version, and where the import, preview, or export workflow slows you down. For sync reports, include the video's frame rate and whether you were playing, looping, or seeking while stopped. Use media you can share publicly. [Open an issue](https://github.com/CrazyFatBoi2005/Sundara/issues/new).

## License

Sundara is available under the [MIT License](LICENSE).
