import CoreImage
import UIKit
import Foundation

/// Runtime discovery and execution share an identical input description.
enum RuntimeFilters {
    static let all = CIFilter.filterNames(inCategories:nil).sorted().compactMap(describe)
    static let index = Dictionary(all.map { ($0.id.lowercased(),$0) },uniquingKeysWith:{ a,_ in a })

    static func describe(_ name:String) -> FilterDefinition? {
        guard let f = CIFilter(name:name) else { return nil }
        f.setDefaults()
        let attributes = f.attributes
        let categories = attributes[kCIAttributeFilterCategories] as? [String] ?? []
        var reason: String?
        let generator = !f.inputKeys.contains(kCIInputImageKey) && categories.contains(kCICategoryGenerator)
        if !generator && !f.inputKeys.contains(kCIInputImageKey) { reason = "Missing primary image" }
        if categories.contains(kCICategoryReduction) || !f.outputKeys.contains(kCIOutputImageKey) {
            reason = "Analysis or reduction output requires an adapter"
        }
        var inputs = [FilterDefinition.Input]()
        for key in f.inputKeys where key != kCIInputImageKey {
            let a = attributes[key] as? [String:Any] ?? [:]
            let type = a[kCIAttributeType] as? String ?? ""
            let cls = a[kCIAttributeClass] as? String ?? ""
            let value = a[kCIAttributeDefault] ?? f.value(forKey:key)
            func number(_ key:String) -> Double? {
                guard let d = (a[key] as? NSNumber)?.doubleValue, d.isFinite else { return nil }
                return d
            }
            var kind = FilterDefinition.Kind.unsupported
            var initial = [Double]()
            switch cls {
            case "NSNumber":
                if let n = value as? NSNumber {
                    kind = type == kCIAttributeTypeBoolean ? .toggle :
                        [kCIAttributeTypeInteger,kCIAttributeTypeCount].contains(type) ? .integer :
                        type == kCIAttributeTypeAngle ? .angle : type == kCIAttributeTypeDistance ? .distance : .scalar
                    initial = [n.doubleValue]
                }
            case "CIVector":
                if let v = value as? CIVector, (1...16).contains(v.count) {
                    kind = type.contains("Position") ? .position : .vector
                    initial = (0..<v.count).map { Double(v.value(at:$0)) }
                }
            case "CIColor":
                if let c = value as? CIColor {
                    kind = .color
                    initial = [c.red,c.green,c.blue,c.alpha].map { Double($0) }
                }
            case "NSValue" where type == kCIAttributeTypeTransform:
                kind = .affine
                let t = (value as? NSValue)?.cgAffineTransformValue ?? .identity
                initial = [t.a,t.b,t.c,t.d,t.tx,t.ty].map { Double($0) }
            case "CIImage":
                if key == kCIInputBackgroundImageKey || key == kCIInputTargetImageKey || key == kCIInputMaskImageKey {
                    kind = .image
                    initial = [0] // explicit same-frame reference
                }
            default: break
            }
            if kind == .unsupported || !initial.allSatisfy(\.isFinite) {
                reason = "Needs adapter for " + key + " (" + cls + ")"
                initial = []
            }
            let units = kind == .angle ? "radians" : kind == .distance || kind == .position ? "pixels" :
                kind == .affine ? "a,b,c,d,tx,ty" : kind == .color ? "RGBA" : "native"
            inputs.append(.init(id:key,kind:kind,type:type,nativeClass:cls,units:units,initial:initial,min:number(kCIAttributeMin),
                max:number(kCIAttributeMax),sliderMin:number(kCIAttributeSliderMin),sliderMax:number(kCIAttributeSliderMax)))
        }
        return FilterDefinition(id:name,title:CIFilter.localizedName(forFilterName:name) ?? name,categories:categories,summary:(attributes[kCIAttributeDescription] as? String) ?? name,
            adapter:generator ? "generator" : "frame", framework:"Core Image",
            extent:"Crop to incoming extent",classification:reason == nil ? "implemented, experimental" : "adapter required",
            preview:reason == nil,export:reason == nil,
            requirements:["native limited Rec.709 8-bit","Apple composition or AVC writer"],inputs:inputs,limitation:reason)
    }

    static func validate(_ steps:[FilterStep]) throws {
        guard Set(steps.map(\.id)).count == steps.count else {
            throw StudioError.message("Effect instance identifiers must be unique.")
        }
        for step in steps where step.enabled {
            guard let spec = index[step.name.lowercased()], spec.id == step.name else {
                throw StudioError.message("Unknown Core Image filter " + step.name)
            }
            if let reason = spec.limitation { throw StudioError.message(reason) }
            for (key,values) in step.values {
                guard let input = spec.inputs.first(where: { $0.id == key }),
                      values.count == input.initial.count, !values.isEmpty else {
                    throw StudioError.message("Unknown parameter or wrong component count for " + key)
                }
                if input.kind == .affine, abs(values[0]*values[3] - values[1]*values[2]) < 1e-9 {
                    throw StudioError.message("Singular affine transform.")
                }
                for n in values {
                    var valid = n.isFinite
                    switch input.kind {
                    case .toggle,.image: valid = valid && (n == 0 || n == 1)
                    case .integer: valid = valid && n.rounded() == n
                    default: break
                    }
                    guard valid else { throw StudioError.message("Invalid \(key) value \(n) for \(spec.id).") }
                }
            }
        }
    }

    static func apply(_ steps:[FilterStep], to source:CIImage) throws -> CIImage {
        try validate(steps)
        let canvas = source.extent
        var current = source
        for step in steps where step.enabled {
            try Task.checkCancellation()
            guard let spec = index[step.name.lowercased()] else {
                throw StudioError.message("Application adapter unavailable for Core Image filter \(step.name). Its imported operation is retained.")
            }
            guard let filter = CIFilter(name:spec.id) else {
                throw NativeExecutionFailure.rejected(component: "Core Image", operation: "CIFilter(name:)",
                    stage: "filter execution", result: "returned nil for runtime-discovered filter \(step.name)",
                    requested: ["filter": step.name])
            }
            filter.setDefaults()
            if spec.adapter != "generator" { filter.setValue(current,forKey:kCIInputImageKey) }
            for input in spec.inputs {
                if input.kind == .image {
                    filter.setValue(step.values[input.id] == [1] ? current : source,forKey:input.id)
                    continue
                }
                guard let values = step.values[input.id] else { continue }
                let object: Any
                switch input.kind {
                case .affine:
                    object = NSValue(cgAffineTransform:CGAffineTransform(a:values[0],b:values[1],c:values[2],d:values[3],tx:values[4],ty:values[5]))
                case .color: object = CIColor(red:values[0],green:values[1],blue:values[2],alpha:values[3])
                case .position,.vector:
                    object = CIVector(values:values.map { CGFloat($0) },count:values.count)
                default: object = NSNumber(value:values[0])
                }
                filter.setValue(object,forKey:input.id)
            }
            guard let result = filter.outputImage else {
                throw NativeExecutionFailure.rejected(component: "Core Image", operation: "outputImage",
                    stage: "filter execution", result: "returned nil for runtime-discovered filter \(step.name)",
                    requested: ["filter": step.name])
            }
            guard !result.extent.isEmpty, result.extent.isInfinite || result.extent.intersects(canvas) else {
                throw StudioError.message("Application extent policy found no visible output from " + step.name)
            }
            current = result.cropped(to:canvas)
        }
        return current
    }
}
