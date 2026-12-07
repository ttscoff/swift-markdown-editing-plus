import AppKit
import ObjectiveC

private var markdownControllerKey: UInt8 = 0

extension NSTextView {
    /// Associated Markdown editing controller for an existing `NSTextView` subclass.
    ///
    /// Set this, then forward `insertText`, `insertNewline`, `insertTab`,
    /// `insertBacktab`, `deleteBackward`, `paste`, `keyDown`, `doCommand(by:)`,
    /// and optionally `mouseDown` / completions into the controller.
    public var markdown_associatedController: MarkdownEditingController? {
        get {
            objc_getAssociatedObject(self, &markdownControllerKey) as? MarkdownEditingController
        }
        set {
            objc_setAssociatedObject(
                self,
                &markdownControllerKey,
                newValue,
                .OBJC_ASSOCIATION_RETAIN_NONATOMIC
            )
            newValue?.attach(to: self)
        }
    }

    /// Convenience accessor used in host apps: `textView.markdown.configuration = ...`
    public var markdown: MarkdownEditingController {
        if let existing = markdown_associatedController {
            return existing
        }
        let controller = MarkdownEditingController()
        markdown_associatedController = controller
        return controller
    }
}
