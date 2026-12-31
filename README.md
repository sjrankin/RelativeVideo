# RelativeVideo

An iPhone app (iOS 26 or later) that records time-lapse and slow-motion video.

- **Slow motion**: 2×, 4×, 8×, or 16× slower. The camera captures at 60, 120, or 240 frames per
  second and the video plays at 30. Up to 8×, every output frame is a real frame. 16× also
  captures at 240, then makes the in-between frames after you stop recording. If the phone
  cannot make them, each frame is shown twice instead.
- **Time-lapse**: 2×, 5×, 10×, 15×, or 30× faster.
- **Sound** (on by default) is resampled to match the video. Slow motion lowers the pitch;
  time-lapse raises it. At high time-lapse speeds, sounds that would end up above the range of
  hearing are filtered out.
- Videos are saved to Photos and can be shared with the system share sheet.

Which speeds are offered depends on the camera. The Simulator has no camera, so recording needs a
real iPhone.
