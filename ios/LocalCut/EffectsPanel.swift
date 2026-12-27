import SwiftUI

struct EffectsPanel: View {
    let studio: StudioCompositionRoot
    private var project: EditingProject { studio.editProject }
    @Environment(\.dismiss) private var close
    @State private var search = ""
    @State private var issue = ""
    @AppStorage("LocalCut.favorites") private var favorites = ""
    @AppStorage("LocalCut.recentFilters") private var recent = ""
    @State private var category = "All"
    @State private var snapshot: [FilterStep]?
    @State private var catalog = [FilterDefinition]()
    private static let favorites = ["CIExposureAdjust","CIHighlightShadowAdjust","CITemperatureAndTint","CIWhitePointAdjust",
        "CIVibrance","CIColorControls","CIToneCurve","CINoiseReduction","CISharpenLuminance","CIUnsharpMask",
        "CIGammaAdjust","CIColorMonochrome","CILanczosScaleTransform"]
    private var matches: [FilterDefinition] {
        catalog.filter { spec in
            let visible = category == "All" || spec.categories.contains(category) ||
                (category == "Favorites" && favorites.split(separator:",").contains(Substring(spec.id))) ||
                (category == "Recent" && recent.split(separator:",").contains(Substring(spec.id))) ||
                (category == "Implemented" && spec.limitation == nil) ||
                (category == "Adapter required" && spec.limitation != nil)
            return visible && (search.isEmpty || (spec.id+" "+spec.title+" "+spec.framework+" "+spec.status).localizedCaseInsensitiveContains(search))
        }
    }

    var body: some View {
        List {
            Section {
                HStack {
                    Button("Undo") { project.undo() }.disabled(project.undoStack.isEmpty)
                    Button("Redo") { project.redo() }.disabled(project.redoStack.isEmpty)
                    Spacer()
                    Menu("Stack") {
                        Button(project.bypass ? "Use effects" : "Bypass all effects") { project.bypass.toggle() }
                        Button("Capture A") { snapshot = project.effects }
                        if let snapshot {
                            Button("Swap A/B") { self.snapshot = project.effects; project.effects = snapshot }
                            Button("Copy A to current") { project.effects = snapshot }
                        }
                        Button("Reset parameters") { project.effects = project.effects.map { var s = $0; s.values = [:]; return s } }
                    }
                }.buttonStyle(.borderless)
                if project.bypass { Text("Runtime effects bypassed").foregroundStyle(.orange) }
                Menu("Quick filters") {
                    ForEach(Self.favorites,id:\.self) { id in
                        if let spec = catalog.first(where:{ $0.id == id }), spec.limitation == nil {
                            Button(spec.title) {
                                do {
                                    let stack = try ProcessingAPI.edit("ci add " + id,steps:project.effects)
                                    project.effects = stack
                                    issue = ""
                                } catch { issue = error.localizedDescription }
                            }
                        }
                    }
                }
                OutputActions(capabilities:studio.capabilities)
                NavigationLink("Inspect frame, wipe and histogram") { FrameInspector(studio:studio) }
                HStack {
                    Button("Before") { show(true) }
                    Spacer()
                    Button("After") { show(false) }
                    Spacer()
                    EditButton()
                }.buttonStyle(.borderless)
                if !issue.isEmpty { Text(issue).foregroundStyle(.orange) }
                Toggle("Bypass stack in preview only",isOn: Binding(get:{studio.livePreview.previewBypass},set:{studio.livePreview.previewBypass = $0; studio.livePreview.refresh()}))
            }
            Section("Stack · top to bottom") {
                if project.effects.isEmpty { Text("Choose a filter below. Select a step to adjust it.").foregroundStyle(.secondary) }
                ForEach(project.effects) { step in
                    HStack {
                        Toggle("Enable", isOn:binding(step).enabled).labelsHidden()
                        NavigationLink(step.name) {
                            FilterControls(step:binding(step))
                        }.accessibilityIdentifier("stack." + step.name)
                    }
                    .swipeActions(edge:.leading) {
                        Button("Duplicate") { duplicate(step) }
                    }
                }
                .onDelete { project.effects.remove(atOffsets:$0) }
                .onMove { project.effects.move(fromOffsets:$0,toOffset:$1) }
            }
            Section("Core Image · \(matches.count) discovered") {
                Picker("Category",selection:$category) {
                    ForEach(["All","Favorites","Recent","Implemented","Adapter required"] + Set(catalog.flatMap(\.categories)).sorted(),id:\.self) { key in
                        Text(key.replacingOccurrences(of:"CICategory",with:"")).tag(key)
                    }
                }
                TextField("Search filters",text:$search).autocorrectionDisabled().textInputAutocapitalization(.never)
                ForEach(matches) { spec in
                    NavigationLink {
                        FilterDetail(spec:spec,project:project)
                    } label: {
                        VStack(alignment:.leading) {
                            Text(spec.title)
                                .accessibilityIdentifier("filter." + spec.id)
                            Text(spec.id).font(.caption.monospaced())
                            if let reason = spec.limitation { Text(reason).font(.caption).foregroundStyle(.secondary) }
                        }
                    }
                    .swipeActions {
                        Button("Favorite") {
                            var ids = Set(favorites.split(separator:",").map(String.init))
                            if !ids.insert(spec.id).inserted { ids.remove(spec.id) }
                            favorites = ids.sorted().joined(separator:",")
                        }.tint(.orange)
                    }
                }
            }
        }
        .onChange(of:project.effects.map(\.id)) { _,_ in
            guard let name = project.effects.last?.name else { return }
            recent = ([name]+recent.split(separator:",").map(String.init).filter { $0 != name }).prefix(16).joined(separator:",")
        }
        .task { catalog = await Task.detached { RuntimeFilters.all }.value }
    }

    private func show(_ before:Bool) {
        studio.playback.select(.source)
        studio.livePreview.comparing = before
        studio.livePreview.refresh()
        close()
    }

    private func binding(_ step:FilterStep) -> Binding<FilterStep> {
        Binding(get:{ project.effects.first { $0.id == step.id } ?? step },set:{ replacement in
            if let i = project.effects.firstIndex(where:{ $0.id == step.id }) {
                project.effects[i] = replacement
            }
        })
    }

    private func duplicate(_ step:FilterStep) {
        guard let i = project.effects.firstIndex(where:{ $0.id == step.id }) else {
            issue = "This effect is no longer in the current processing stack."; return
        }
        var copy = step
        copy.id = UUID()
        project.effects.insert(copy,at:i+1)
    }
}

private struct FilterDetail: View {
    let spec: FilterDefinition
    let project: EditingProject
    @Environment(\.dismiss) private var back
    @State private var issue = ""
    var body: some View {
        Form {
            Text(spec.id).font(.headline.monospaced())
            Text(spec.status)
            Text(spec.summary)
            if spec.adapter == "generator" { Text("Generator replaces the incoming image.") }
            if spec.limitation == nil {
                Button("Add to stack") {
                    do {
                        let proposed = project.effects + [FilterStep(name:spec.id)]
                        try RuntimeFilters.validate(proposed)
                        project.effects = proposed
                        back()
                    } catch { issue = error.localizedDescription }
                }
            }
            if !issue.isEmpty { Text(issue) }
            ForEach(spec.inputs) { input in
                LabeledContent(input.id,value:input.kind.rawValue + " " + String(describing:input.initial))
            }
            Text("Experimental. Output is cropped to the incoming canvas. Transparent areas may appear black. Extra images use this frame only.")
        }.navigationTitle(spec.title)
    }
}

private struct FilterControls: View {
    @Binding var step: FilterStep
    @State private var issue = ""
    var body: some View {
        Form {
            Toggle("Enabled",isOn:$step.enabled)
            Button("Reset parameters") { step.values = [:]; issue = "" }
            if !issue.isEmpty { Text(issue).foregroundStyle(.orange) }
            if let spec = RuntimeFilters.index[step.name.lowercased()] {
                ForEach(spec.inputs) { input in
                    Section(input.id + " · " + input.kind.rawValue + " · " + input.units) {
                        if step.values[input.id] == nil || step.values[input.id]?.count == input.initial.count {
                            controls(input)
                        }
                        Button("Reset " + input.id) { step.values[input.id] = nil; issue = "" }
                    }
                }
            }
        }.navigationTitle(step.name)
    }

    private func value(_ input:FilterDefinition.Input,_ i:Int) -> Binding<Double> {
        Binding(get:{ (step.values[input.id] ?? input.initial)[i] }, set:{ number in
            var proposed = step
            proposed.values[input.id,default:input.initial][i] = number
            do { try RuntimeFilters.validate([proposed]); step = proposed; issue = "" }
            catch { issue = error.localizedDescription }
        })
    }

    @ViewBuilder private func controls(_ input:FilterDefinition.Input) -> some View {
        switch input.kind {
        case .image:
            Picker("Frame input",selection:value(input,0)) {
                Text("Stack original").tag(0.0)
                Text("Previous step").tag(1.0)
            }
        case .toggle:
            Toggle("On",isOn:Binding(get:{ value(input,0).wrappedValue != 0 },
                                      set:{ value(input,0).wrappedValue = $0 ? 1 : 0 }))
        default:
            ForEach(input.initial.indices,id:\.self) { i in
                let v = value(input,i)
                let label = input.kind == .color ? ["Red","Green","Blue","Alpha"][i] :
                    input.kind == .position ? (i == 0 ? "X" : "Y") : "Value \(i+1)"
                LabeledContent(label) {
                    TextField(label,value:v,format:.number).multilineTextAlignment(.trailing)
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                }
                let lo = input.kind == .color ? 0.0 : input.sliderMin ?? input.min
                let hi = input.kind == .color ? 1.0 : input.sliderMax ?? input.max
                if let lo, let hi, hi > lo, (lo...hi).contains(v.wrappedValue) {
                    if input.kind == .integer {
                        Stepper(label,value:v,in:lo...hi,step:1)
                    } else { Slider(value:v,in:lo...hi).accessibilityLabel(label).accessibilityIdentifier("parameter." + input.id) }
                }
            }
            if let lo = input.min, let hi = input.max {
                Text("Framework-reported range \(lo.formatted()) to \(hi.formatted()); manual values may go beyond it").font(.caption)
            }
            if input.kind == .angle { Text("Radians").font(.caption) }
        }
    }
}
