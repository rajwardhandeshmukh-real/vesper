import SceneKit
@testable import BloomCore

extension BloomScene {
    /// One frame, as the app draws it: what changed is handed to SceneKit, and what the frame used is given
    /// back, before the next. (A whole song's frames in one go would otherwise pile up, gigabytes of them.)
    func frame(dt: Float, level: Float = 0) {
        autoreleasepool {
            tick(dt: dt, level: level)
            SCNTransaction.flush()
        }
    }
}
