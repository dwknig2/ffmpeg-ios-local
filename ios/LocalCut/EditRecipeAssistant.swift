import SwiftUI

import FoundationModels

@Generable
private enum SuggestedDeinterlace {
    case off
    case bwdif
    case bwdifTwoX
}

@Generable
private enum SuggestedDenoise {
    case off
    case hqdn3d
    case nlmeans
    case temporal
    case combined
}

@Generable
private enum SuggestedWidth {
    case keep
    case w480
    case w640
    case w720
    case w854
    case w1280
    case w1440
    case w1920
    case w2560
    case w3840
}

@Generable
private enum SuggestedScaleFilter {
    case lanczos
    case spline
    case bicubic
    case bilinear
    case area
    case nearest
}

@Generable
private struct SuggestedEditRecipe {
    @Guide(description: "Use BWDIF only when the request asks to deinterlace interlaced footage. Choose double rate only when preserving field motion is requested.")
    var deinterlace: SuggestedDeinterlace

    @Guide(description: "Choose a denoiser only when the request asks to reduce visible video noise. Prefer HQDN3D for a light cleanup, NLMeans for stronger detail-preserving cleanup, and off when not requested.")
    var denoise: SuggestedDenoise

    @Guide(description: "Enable these only when explicitly requested or clearly needed by the described source problem.")
    var deblock: Bool
    var deband: Bool
    var deflicker: Bool
    var stabilize: Bool
    var audioDenoise: Bool

    @Guide(description: "Choose an output width only when the request specifies a target size. Keep the current size otherwise.")
    var width: SuggestedWidth

    @Guide(description: "Select a conventional scaling filter that matches the requested look. This is resampling, not AI detail recovery.")
    var scaleFilter: SuggestedScaleFilter

    @Guide(description: "Set a restrained sharpening amount from 0.0 to 1.0. Use 0 when not requested.", .range(0.0...1.0))
    var sharpen: Double

    @Guide(description: "Give one short sentence describing the proposed settings and any important limitation.")
    var explanation: String
}

/// Optional natural-language front end for the existing, explicit FFmpeg edit controls.
/// Foundation Models interprets requests; it never creates FFmpeg arguments or runs filters.
struct EditRecipeAssistant: View {
    let studio: StudioCompositionRoot
    let canGenerate: Bool
    let canApply: Bool
    let problem: (EditRecipeProposal) -> String?
    let onApply: (EditRecipeProposal) -> Void

    @State private var request = ""
    @State private var isGenerating = false
    @State private var errorMessage: String?

    @State private var suggestion: SuggestedEditRecipe?

    var body: some View {
        Form {
            Section("Apple · local analysis") {
                NavigationLink("Measure and review restoration") { RestorationPanel(studio:studio) }
                    .accessibilityIdentifier("localRestoration")
            }
            if studio.editProject.exportEngine == "FFmpeg" && !studio.editProject.ffmpeg.useCustom {
                legacyContent
            }
        }
    }

    @ViewBuilder private var legacyContent: some View {
            Section("Existing FFmpeg recipe assistant") {
                TextField("For example: Deinterlace this tape and make a 1080p test", text: $request, axis: .vertical)
                    .lineLimit(3...6)
                    .textInputAutocapitalization(.sentences)
                Text("The on-device model proposes settings for review. It does not edit or export until you apply them.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            foundationModelsContent

            if let errorMessage {
                Section {
                    Label(errorMessage, systemImage: "exclamationmark.triangle")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
    }

    @Environment(\.dismiss) private var dismiss

    @ViewBuilder
    private var foundationModelsContent: some View {
        if !SystemLanguageModel.default.supportsLocale() {
            Section("Availability") {
                Text("Apple Foundation Models doesn't support the current app language yet. Manual editing controls remain available.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        } else {
            modelAvailabilityContent
        }
    }

    @ViewBuilder
    private var modelAvailabilityContent: some View {
        switch SystemLanguageModel.default.availability {
        case .available:
            Section {
                Button {
                    Task { await generateSuggestion() }
                } label: {
                    if isGenerating {
                        Label("Preparing suggestion…", systemImage: "hourglass")
                    } else {
                        Label("Suggest edit settings", systemImage: "sparkles")
                    }
                }
                .disabled(request.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isGenerating || !canGenerate)
            } footer: {
                Text("Runs locally when Apple Intelligence is available. Generated values are limited to Local Cut's supported edit settings.")
            }

            if let suggestion {
                Section("Review suggestion") {
                    Text(suggestion.explanation)
                        .font(.subheadline)
                    Text("Applying replaces the listed cleanup and size settings. It switches to standard FFmpeg controls; any saved custom arguments stay stored but are turned off.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    LabeledContent("Deinterlace", value: deinterlaceLabel(suggestion.deinterlace))
                    LabeledContent("Video denoise", value: denoiseLabel(suggestion.denoise))
                    LabeledContent("Output width", value: widthLabel(suggestion.width))
                    LabeledContent("Scaling", value: scaleLabel(suggestion.scaleFilter))
                    LabeledContent("Sharpen", value: suggestion.sharpen.formatted(.number.precision(.fractionLength(0...1))))
                    if suggestion.deblock { Label("Block artifact reduction", systemImage: "checkmark") }
                    if suggestion.deband { Label("Color banding reduction", systemImage: "checkmark") }
                    if suggestion.deflicker { Label("Flicker reduction", systemImage: "checkmark") }
                    if suggestion.stabilize { Label("Camera stabilization", systemImage: "checkmark") }
                    if suggestion.audioDenoise { Label("Audio noise reduction", systemImage: "checkmark") }

                    let conflict = problem(proposal(suggestion))
                    if let conflict { Text(conflict).foregroundStyle(.orange) }
                    Button("Apply to FFmpeg controls") {
                        let edit = proposal(suggestion)
                        guard problem(edit) == nil else { return }
                        onApply(edit)
                        dismiss()
                    }
                        .fontWeight(.semibold)
                        .disabled(!canApply || conflict != nil)
                    Button("Discard suggestion", role: .destructive) { self.suggestion = nil }
                }
            }
        case .unavailable(.modelNotReady):
            Section("Availability") {
                Text("Apple's on-device model isn't ready yet. Try again after it finishes preparing.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        case .unavailable:
            Section("Availability") {
                Text("Apple Foundation Models isn't available on this device or language configuration. Manual editing controls remain available.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        @unknown default:
            Section("Availability") {
                Text("Apple Foundation Models is currently unavailable. Manual editing controls remain available.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    @MainActor
    private func generateSuggestion() async {
        errorMessage = nil
        suggestion = nil
        isGenerating = true
        defer { isGenerating = false }

        let prompt = """
        Convert this video-edit request into a conservative Local Cut recipe: \(request)

        Only select supported settings represented by the schema. Do not invent filters, commands, files, or actions. Do not upscale unless a target width is named. Conventional scaling cannot restore missing detail. Leave every unrequested correction disabled. Explain the proposal briefly and mention that a short test export is the way to judge it.
        """

        do {
            let response = try await LanguageModelSession(model: SystemLanguageModel.default).respond(to: prompt, generating: SuggestedEditRecipe.self)
            suggestion = response.content
        } catch {
            errorMessage = "Couldn't create a suggestion: \(error.localizedDescription)"
        }
    }

    private func proposal(_ recipe: SuggestedEditRecipe) -> EditRecipeProposal {
        EditRecipeProposal(
            deinterlace: proposalDeinterlace(recipe.deinterlace),
            denoise: proposalDenoise(recipe.denoise),
            deblock: recipe.deblock,
            deband: recipe.deband,
            deflicker: recipe.deflicker,
            stabilize: recipe.stabilize,
            audioDenoise: recipe.audioDenoise,
            width: proposalWidth(recipe.width),
            scaleFilter: proposalScaleFilter(recipe.scaleFilter),
            sharpen: recipe.sharpen
        )
    }

    private func proposalDeinterlace(_ value: SuggestedDeinterlace) -> EditRecipeProposal.Deinterlace {
        switch value {
        case .off: .off
        case .bwdif: .bwdif
        case .bwdifTwoX: .bwdifTwoX
        }
    }

    private func proposalDenoise(_ value: SuggestedDenoise) -> EditRecipeProposal.Denoise {
        switch value {
        case .off: .off
        case .hqdn3d: .hqdn3d
        case .nlmeans: .nlmeans
        case .temporal: .temporal
        case .combined: .combined
        }
    }

    private func proposalWidth(_ value: SuggestedWidth) -> EditRecipeProposal.Width {
        switch value {
        case .keep: .keep
        case .w480: .w480
        case .w640: .w640
        case .w720: .w720
        case .w854: .w854
        case .w1280: .w1280
        case .w1440: .w1440
        case .w1920: .w1920
        case .w2560: .w2560
        case .w3840: .w3840
        }
    }

    private func proposalScaleFilter(_ value: SuggestedScaleFilter) -> EditRecipeProposal.ScaleFilter {
        switch value {
        case .lanczos: .lanczos
        case .spline: .spline
        case .bicubic: .bicubic
        case .bilinear: .bilinear
        case .area: .area
        case .nearest: .nearest
        }
    }

    private func deinterlaceLabel(_ value: SuggestedDeinterlace) -> String {
        switch value {
        case .off: "Off"
        case .bwdif: "BWDIF · same rate"
        case .bwdifTwoX: "BWDIF · double rate"
        }
    }

    private func denoiseLabel(_ value: SuggestedDenoise) -> String {
        switch value {
        case .off: "Off"
        case .hqdn3d: "HQDN3D"
        case .nlmeans: "NLMeans"
        case .temporal: "Temporal"
        case .combined: "Combined"
        }
    }

    private func widthLabel(_ value: SuggestedWidth) -> String {
        switch value {
        case .keep: "Keep cropped size"
        case .w480: "480 px"
        case .w640: "640 px"
        case .w720: "720 px"
        case .w854: "854 px"
        case .w1280: "1280 px"
        case .w1440: "1440 px"
        case .w1920: "1920 px"
        case .w2560: "2560 px"
        case .w3840: "3840 px"
        }
    }

    private func scaleLabel(_ value: SuggestedScaleFilter) -> String {
        switch value {
        case .lanczos: "Lanczos"
        case .spline: "Spline"
        case .bicubic: "Bicubic"
        case .bilinear: "Bilinear"
        case .area: "Area"
        case .nearest: "Nearest"
        }
    }
}
