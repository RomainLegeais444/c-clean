import AppKit

/// La raclette de l'icône, simplifiée pour la barre des menus. Image « modèle » : macOS la colore selon le fond.
enum MenuIcon {
    static let raclette: NSImage = {
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: true) { _ in
            let t = NSAffineTransform()
            t.translateX(by: 9.6, yBy: 8.4)
            t.rotate(byDegrees: 30)
            t.concat()
            NSColor.black.setFill()
            NSBezierPath(roundedRect: NSRect(x: -1.5, y: -7.6, width: 3, height: 10), xRadius: 1.5, yRadius: 1.5).fill()
            NSBezierPath(roundedRect: NSRect(x: -5.8, y: 1, width: 11.6, height: 3), xRadius: 1, yRadius: 1).fill()
            NSBezierPath(roundedRect: NSRect(x: -6.5, y: 5, width: 13, height: 1.4), xRadius: 0.4, yRadius: 0.4).fill()
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "C Clean"
        return image
    }()
}
