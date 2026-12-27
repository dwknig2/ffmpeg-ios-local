import AVFoundation
import CoreImage
import SwiftUI

/// Work on the whole oriented frame first. Windowing the result retains kernel context.
struct FrameStudy {
    struct Pair {
        let before, after, difference, edges: CGImage
        let pts: CMTime
        let index:Int
        let previous,next:CMTime?
        let beforeStats,afterStats: String
        let histogram:[Int]
        let seconds:Double
    }
    @MainActor final class Cache {
        static let shared = Cache()
        struct Key:Equatable {
            let selection:MediaSelection
            let revision:RenderJob.Revision
            let pts:CMTime
            let settings:LivePreviewSettings
            let limit:Int
        }
        var entries:[(Key,Pair)] = []
        var hits = 0
        var misses = 0
        func clear() { entries.removeAll(); context.clearCaches() }
        func read(_ key:Key,url:URL) async throws -> Pair {
            if let match = entries.first(where:{ $0.0 == key }) {
                hits += 1
                return match.1
            }
            misses += 1
            let result = try await FrameStudy.read(url:url,time:key.pts,settings:key.settings,limit:key.limit)
            try Task.checkCancellation()
            guard try RenderJob.Revision(source:url) == key.revision else { throw StudioError.message("Original changed during preview.") }
            entries = entries.filter { $0.0.selection == key.selection && $0.0.revision == key.revision }
            entries.insert((key,result),at:0)
            var bytes = 0
            entries = Array(entries.prefix(4).prefix { item in
                bytes += item.1.after.width * item.1.after.height * 16
                return bytes <= 48*1024*1024
            })
            return result
        }
    }

    static let context = CIContext(options:[.cacheIntermediates:false,.workingFormat:CIFormat.RGBAh.rawValue])
    static func read(url:URL,time:CMTime,settings:LivePreviewSettings,limit:Int) async throws -> Pair {
        let start = ProcessInfo.processInfo.systemUptime
        let asset = AVURLAsset(url:url)
        let generator = AVAssetImageGenerator(asset:asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width:limit,height:limit)
        generator.requestedTimeToleranceAfter = .zero
        let generated: (CGImage,CMTime)
        do {
            generated = try await withTaskCancellationHandler {
                try await generator.image(at:time)
            } onCancel: { generator.cancelAllCGImageGeneration() }
        } catch {
            if error is CancellationError { throw error }
            throw NativeExecutionFailure.failed(component: "AVAssetImageGenerator", operation: "image(at:)", stage: "frame inspection", error: error,
                requested: ["presentationTime": time.seconds.description])
        }
        let (cg,actual) = generated
        try Task.checkCancellation()
        let tracks: [AVAssetTrack]
        do { tracks = try await asset.loadTracks(withMediaType:.video) }
        catch { throw NativeExecutionFailure.failed(component: "AVURLAsset", operation: "loadTracks(withMediaType:video)", stage: "frame inspection", error: error) }
        guard let track = tracks.first else { throw StudioError.message("No video") }
        let reader: AVAssetReader
        do { reader = try AVAssetReader(asset:asset) }
        catch { throw NativeExecutionFailure.failed(component: "AVAssetReader", operation: "init(asset:)", stage: "frame inspection", error: error) }
        let output = AVAssetReaderTrackOutput(track:track,outputSettings:nil)
        output.alwaysCopiesSampleData = false
        guard reader.canAdd(output) else {
            throw NativeExecutionFailure.rejected(component: "AVAssetReader", operation: "canAdd(frame output)",
                stage: "frame inspection", result: "returned false; AVAssetReader.canAdd does not provide NSError",
                requested: ["output": "compressed presentation sample"])
        }
        reader.add(output)
        let lower = max(.zero,CMTimeSubtract(actual,CMTime(value:1,timescale:1)))
        reader.timeRange = CMTimeRange(start:lower,end:CMTimeAdd(actual,CMTime(value:1,timescale:1)))
        guard reader.startReading() else {
            if let error = reader.error { throw NativeExecutionFailure.failed(component: "AVAssetReader", operation: "startReading()", stage: "frame inspection", error: error) }
            throw NativeExecutionFailure.rejected(component: "AVAssetReader", operation: "startReading()", stage: "frame inspection", result: "returned false; reader.error is nil")
        }
        defer { if reader.status == .reading { reader.cancelReading() } }
        var previous:CMTime?, next:CMTime?, index = 0
        while let buffer = autoreleasepool(invoking:{output.copyNextSampleBuffer()}) {
            try Task.checkCancellation()
            let t = CMSampleBufferGetOutputPresentationTimeStamp(buffer)
            guard t.isNumeric else { continue }
            if t < actual {
                index += 1
                if previous == nil || t > previous! { previous = t }
            }
            if t > actual && (next == nil || t < next!) { next = t }
        }
        guard reader.status == .completed else { throw StudioError.message("Frame scan interrupted") }
        let cropped = LivePreviewCoordinator.cropAndNormalize(CIImage(cgImage:cg),mode:settings.crop,position:settings.cropPosition)
        let base = LivePreviewCoordinator.orient(cropped,rotation:settings.rotation,flip:settings.flip)
        var local = settings
        local.outputWidth = 0
        try RuntimeFilters.validate(local.effects)
        let processed = try LivePreviewCoordinator.applyCoreImageAdjustments(base,settings:local)
        func image(_ ci:CIImage) throws -> CGImage {
            try Task.checkCancellation()
            guard let result = context.createCGImage(ci,from:base.extent) else {
                throw NativeExecutionFailure.rejected(component: "Core Image", operation: "CIContext.createCGImage(_:from:)",
                    stage: "frame inspection", result: "returned nil for the requested image extent",
                    requested: ["width": String(Int(base.extent.width)), "height": String(Int(base.extent.height))])
            }
            return result
        }
        func stats(_ ci:CIImage) -> (String,[Int]) {
            let w = Int(base.extent.width), h = Int(base.extent.height)
            var bytes = [UInt8](repeating:0,count:w*h*4)
            context.render(ci,toBitmap:&bytes,rowBytes:w*4,bounds:base.extent,format:.RGBA8,colorSpace:CGColorSpace(name:CGColorSpace.sRGB))
            var histogram = [Int](repeating:0,count:64)
            var sum = 0.0, squares = 0.0, r = 0, g = 0, b = 0, dark = 0, bright = 0
            for i in stride(from:0,to:bytes.count,by:4) {
                let red = Int(bytes[i]), green = Int(bytes[i+1]), blue = Int(bytes[i+2])
                r += red; g += green; b += blue
                let v = (54*red+183*green+19*blue)/256
                sum += Double(v); squares += Double(v*v); histogram[v/4] += 1
                if v <= 2 { dark += 1 }
                if v >= 253 { bright += 1 }
            }
            let n = max(1,w*h), mean = sum/Double(n)
            let sigma = sqrt(max(0,squares/Double(n)-mean*mean))
            return ("RGB \(r/n)/\(g/n)/\(b/n) · luma \(Int(mean)) ± \(Int(sigma)) · near black/white \(dark)/\(bright) of \(n)",histogram)
        }
        let original = stats(base), edited = stats(processed)
        return Pair(before:try image(base),after:try image(processed),
            difference:try image(processed.applyingFilter("CIDifferenceBlendMode",parameters:[kCIInputBackgroundImageKey:base])),
            edges:try image(processed.applyingFilter("CIEdges")),pts:actual,index:index,previous:previous,next:next,
            beforeStats:original.0,afterStats:edited.0,histogram:edited.1,seconds:ProcessInfo.processInfo.systemUptime-start)
    }
}

struct FrameInspector: View {
    let studio:StudioCompositionRoot
    @State private var pair:FrameStudy.Pair?
    @State private var time = CMTime.zero
    @State private var limit = 960
    @State private var mode = "Wipe"
    @State private var wipe = 0.5
    @State private var zoom = 1.0
    @State private var offset = CGSize.zero
    @State private var anchor = CGSize.zero
    @GestureState private var holding = false
    @State private var issue = ""
    @State private var token = UUID()
    @State private var looping = false

    var body: some View {
        ScrollView {
            VStack(spacing:14) {
                if let p = pair {
                    Picker("Compare",selection:$mode) {
                        ForEach(["Wipe","Pair","Delta","Edges"],id:\.self) { Text($0).tag($0) }
                    }.pickerStyle(.segmented)
                    comparison(p)
                    if mode == "Wipe" { Slider(value:$wipe).accessibilityLabel("Wipe position") }
                    Slider(value:$zoom,in:1...16).accessibilityLabel("Zoom")
                    Text("Drag to pan · hold for original · \(zoom.formatted())×")
                    HStack {
                        Button("Previous") { if let t = p.previous { seek(t) } }.disabled(p.previous == nil)
                        Spacer()
                        Text("Local #\(p.index+1) · \(p.pts.value)/\(p.pts.timescale) s").monospacedDigit()
                        Spacer()
                        Button("Next") { if let t = p.next { seek(t) } }.disabled(p.next == nil)
                    }
                    Button(looping ? "End loop" : "Loop selected trim on player") {
                        looping.toggle()
                        if looping { studio.playback.seek(to:studio.editProject.start,resume:true,exact:true) }
                        else { studio.playback.pause() }
                    }
                    Text("Before · "+p.beforeStats)
                    Text("After · "+p.afterStats)
                    Canvas { ctx,size in
                        let peak = Double(p.histogram.max() ?? 1)
                        for (i,v) in p.histogram.enumerated() {
                            let h = size.height*Double(v)/max(1,peak)
                            ctx.fill(Path(CGRect(x:size.width*Double(i)/64,y:size.height-h,width:size.width/64,height:h)),with:.color(.mint))
                        }
                    }.frame(height:60)
                    ShareLink(item:Image(decorative:p.after,scale:1),preview:SharePreview("Filtered snapshot",image:Image(decorative:p.after,scale:1))) {
                        Label("Share processed snapshot",systemImage:"camera")
                    }
                    Text("Scan and render · \(p.seconds.formatted()) s")
                } else if issue.isEmpty { ProgressView("Scanning presentation times") }
                if !issue.isEmpty { Text(issue) }
                Picker("Preview size",selection:$limit) {
                    ForEach([480,960,1920],id:\.self) { Text("\($0) px").tag($0) }
                }.pickerStyle(.segmented)
                Text("Local index covers up to one second either side. Larger gaps require seeking. SDR preview pixels and radii depend on size. Motion synthesis, export scaling, audio and codec changes require a render.")
            }.font(.caption).padding()
        }
        .navigationTitle("Frame inspection")
        .onAppear {
            studio.playback.pause()
            studio.playback.select(.source)
            time = CMTime(seconds:max(0,studio.playback.time),preferredTimescale:60000)
            token = UUID()
        }
        .onChange(of:studio.libraryStore.currentSelection) { pair = nil; token = UUID(); time = .zero }
        .onChange(of:studio.livePreview.currentSettings) { pair = nil; token = UUID() }
        .onChange(of:limit) { token = UUID() }
        .onChange(of:studio.playback.time) {
            if looping && studio.playback.time >= studio.editProject.end-0.04 {
                studio.playback.seek(to:studio.editProject.start,resume:true,exact:true)
            }
        }
        .onDisappear { if looping { studio.playback.pause() } }
        .task(id:token) {
            let current = token
            guard let url = studio.libraryStore.sourceURL,let selection = studio.libraryStore.currentSelection else { return }
            issue = ""
            pair = nil
            do {
                let key = FrameStudy.Cache.Key(selection:selection,revision:try RenderJob.Revision(source:url),
                    pts:time,settings:studio.livePreview.currentSettings,limit:limit)
                let value = try await FrameStudy.Cache.shared.read(key,url:url)
                if !Task.isCancelled && current == token && selection == studio.libraryStore.currentSelection { pair = value }
            } catch is CancellationError {
                return
            } catch { if current == token { issue = error.localizedDescription } }
        }
    }

    private func seek(_ t:CMTime) {
        looping = false
        studio.playback.pause()
        studio.playback.player.seek(to:t,toleranceBefore:.zero,toleranceAfter:.zero)
        time = t
        token = UUID()
    }

    private func comparison(_ p:FrameStudy.Pair) -> some View {
        func picture(_ cg:CGImage) -> some View {
            Image(decorative:cg,scale:1).resizable().interpolation(.none).scaledToFit()
                .scaleEffect(zoom).offset(offset).clipped()
        }
        return Group {
            if holding { picture(p.before) }
            else if mode == "Pair" { HStack { picture(p.before); picture(p.after) } }
            else if mode == "Delta" { picture(p.difference) }
            else if mode == "Edges" { picture(p.edges) }
            else { picture(p.after).overlay { picture(p.before).mask { GeometryReader { g in Rectangle().frame(width:g.size.width*wipe) } } } }
        }.frame(height:230).clipped().contentShape(Rectangle())
        .gesture(DragGesture().onChanged { v in
            offset = CGSize(width:anchor.width+v.translation.width,height:anchor.height+v.translation.height)
        }.onEnded { _ in anchor = offset })
        .simultaneousGesture(LongPressGesture(minimumDuration:0.25).updating($holding) { value,state,_ in state = value })
        .onTapGesture(count:2) { offset = .zero; anchor = .zero; zoom = 1 }
    }
}
