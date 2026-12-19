import SwiftUI

struct CropPanel: View {
    @Bindable var project: EditingProject
    let choices: EditorChoices
    @Binding var rotation: String
    @Binding var flip: String

    var body: some View {
        Form {
            Picker("Frame", selection: $project.crop) {
                ForEach(CropMode.allCases) { Text($0.rawValue).tag($0).disabled(!choices.canCrop($0)) }
            }
            if project.crop != .original {
                Slider(value: $project.cropPosition, in: 0...1)
                Text("Vertical position · \(Int(project.cropPosition * 100))%")
            }
            Picker("Rotation", selection: $rotation) {
                ForEach(["None", "90°", "180°", "270°"], id: \.self) { Text($0).disabled(!choices.allows(\.rotation, $0)) }
            }
            Picker("Flip", selection: $flip) {
                ForEach(["None", "Horizontal", "Vertical", "Both"], id: \.self) { Text($0).disabled(!choices.allows(\.flip, $0)) }
            }
            Text("Rotation and mirroring preview and export with Core Image on Apple, or FFmpeg filters with FFmpeg.")
                .font(.caption).foregroundStyle(.secondary)
        }.disabled(choices.expert || !choices.canRender)
    }
}
