import AppKit
import AudioUnit
import CoreAudioKit
import Redbird
import RedbirdCore

@objc(RedbirdAUViewController)
final class AudioUnitViewController: AUViewController, AUAudioUnitFactory {
    private var unit: RackAudioUnit?
    func createAudioUnit(with componentDescription: AudioComponentDescription) throws -> AUAudioUnit {
        let au = try RackAudioUnit(componentDescription: componentDescription, options: [])
        DispatchQueue.main.async { [weak self] in
            self?.unit = au
            self?.installEditor()
        }
        return au
    }
    override func loadView() {
        view = NSView(frame: NSRect(x: 0, y: 0, width: 1360, height: 820))
        view.autoresizingMask = [.width, .height]
        installEditor()
    }
    private func installEditor() {
        guard isViewLoaded, children.isEmpty, let unit else { return }
        let editor = makeAudioUnitRackController(unit: unit)
        addChild(editor); editor.view.frame = view.bounds
        editor.view.autoresizingMask = [.width, .height]; view.addSubview(editor.view)
        preferredContentSize = NSSize(width: 1360, height: 820)
    }
}

// macOS app-extension process entry; PluginKit supplies the extension context.
// The linker selects _NSExtensionMain from the extension runtime.
