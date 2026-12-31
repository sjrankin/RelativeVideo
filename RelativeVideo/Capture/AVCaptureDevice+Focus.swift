import AVFoundation

extension AVCaptureDevice {
    /// Aims focus and exposure at `point`, given in the device's 0 to 1 coordinates. The caller
    /// must hold the configuration lock. Returns `false` if the camera can do neither.
    @discardableResult
    func aim(at point: CGPoint, focusMode wantedFocus: FocusMode) -> Bool {
        var isAimed = false
        if isFocusPointOfInterestSupported, isFocusModeSupported(wantedFocus) {
            focusPointOfInterest = point
            focusMode = wantedFocus
            isAimed = true
        }
        if isExposurePointOfInterestSupported, isExposureModeSupported(.continuousAutoExposure) {
            exposurePointOfInterest = point
            exposureMode = .continuousAutoExposure
            isAimed = true
        }
        return isAimed
    }
}
