import SwiftUI

struct NativeVerticalSlider: NSViewRepresentable {
    @Binding var value: Double
    let range: ClosedRange<Double>
    let label: String
    var percentage = false
    func makeCoordinator() -> Coordinator { Coordinator(self) }
    func makeNSView(context: Context) -> NSSlider {
        let slider = NSSlider(frame: NSRect(x: 0, y: 0, width: 28, height: 128))
        slider.isContinuous = true
        slider.target = context.coordinator
        slider.action = #selector(Coordinator.changed(_:))
        return slider
    }
    func updateNSView(_ slider: NSSlider, context: Context) {
        context.coordinator.parent = self
        slider.minValue = range.lowerBound; slider.maxValue = range.upperBound
        slider.doubleValue = value
        slider.setAccessibilityLabel(label)
        slider.setAccessibilityValueDescription(percentage ? "\(Int(value * 100)) percent" : String(format: "%.1f decibels", value))
    }
    final class Coordinator: NSObject {
        var parent: NativeVerticalSlider
        init(_ parent: NativeVerticalSlider) { self.parent = parent }
        @objc func changed(_ slider: NSSlider) { parent.value = slider.doubleValue }
    }
}
