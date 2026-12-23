import Foundation
import CoreGraphics

/// RGB colour used by effects (kept platform-neutral so it is easy to test).
struct RGB: Equatable, Hashable, Codable {
    var r: CGFloat, g: CGFloat, b: CGFloat
    init(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat) { self.r = r; self.g = g; self.b = b }
    init(hex: UInt32) {
        r = CGFloat((hex >> 16) & 0xFF) / 255
        g = CGFloat((hex >> 8) & 0xFF) / 255
        b = CGFloat(hex & 0xFF) / 255
    }
    var luminance: CGFloat { 0.2126 * r + 0.7152 * g + 0.0722 * b }
}

enum InterfaceGender: String, CaseIterable, Identifiable, Codable {
    case female = "Female", male = "Male"
    var id: String { rawValue }
}

/// Five-step strength picker shown as A–E in the tool screen.
enum Strength: Int, CaseIterable, Identifiable, Codable {
    case a, b, c, d, e
    var id: Int { rawValue }
    var label: String { ["A", "B", "C", "D", "E"][rawValue] }
    /// 0.2 ... 1.0
    var level: Double { Double(rawValue + 1) / 5.0 }
}

enum ToolKind: String, CaseIterable, Identifiable, Codable {
    // AI (server) tools
    case beards, hairstyles, smiles, emotions, age, gender, glasses, headshots, remover, hair, eyeColors
    // On-device tools
    case retouch, makeup, hairColors, reshape, filters, adjustments, glow, backgrounds, blur, crop

    var id: String { rawValue }

    var title: String {
        switch self {
        case .beards: return "Beards"
        case .hairstyles: return "Hairstyles"
        case .smiles: return "Smiles"
        case .emotions: return "Emotions"
        case .age: return "Age"
        case .gender: return "Gender"
        case .glasses: return "Glasses"
        case .headshots: return "Headshots"
        case .remover: return "Remover"
        case .hair: return "Hair"
        case .eyeColors: return "Eye colors"
        case .retouch: return "Retouch"
        case .makeup: return "Makeup"
        case .hairColors: return "Hair colors"
        case .reshape: return "Reshape"
        case .filters: return "Filters"
        case .adjustments: return "Adjustments"
        case .glow: return "Glow"
        case .backgrounds: return "Backgrounds"
        case .blur: return "Blur"
        case .crop: return "Crop"
        }
    }

    /// SF Symbol for the tool tray.
    var symbol: String {
        switch self {
        case .beards: return "mustache"
        case .hairstyles: return "scissors"
        case .smiles: return "face.smiling"
        case .emotions: return "theatermasks"
        case .age: return "hourglass"
        case .gender: return "arrow.left.arrow.right.circle"
        case .glasses: return "eyeglasses"
        case .headshots: return "person.crop.square"
        case .remover: return "eraser"
        case .hair: return "wind"
        case .eyeColors: return "eye"
        case .retouch: return "bandage"
        case .makeup: return "paintbrush.pointed"
        case .hairColors: return "paintpalette"
        case .reshape: return "square.grid.3x3"
        case .filters: return "camera.filters"
        case .adjustments: return "slider.horizontal.3"
        case .glow: return "sparkles"
        case .backgrounds: return "photo.on.rectangle"
        case .blur: return "aqi.medium"
        case .crop: return "crop"
        }
    }

    /// Server effect id, nil for on-device tools.
    var aiEffect: String? {
        switch self {
        case .beards, .hairstyles, .smiles, .emotions, .age, .gender, .glasses, .headshots, .remover, .hair, .hairColors,
             .eyeColors:
            return rawValue
        default: return nil
        }
    }

    var isAI: Bool { aiEffect != nil }

    /// Whether the A–E strength picker applies.
    var usesStrength: Bool {
        switch self {
        case .retouch, .makeup, .reshape, .filters, .glow, .blur: return true
        default: return false
        }
    }

    var needsFace: Bool {
        switch self {
        case .makeup, .reshape, .eyeColors: return true
        default: return false
        }
    }

    var needsPerson: Bool {
        switch self {
        case .backgrounds, .blur: return true
        default: return false
        }
    }

    /// Tools in the order shown in the editor tray for the selected interface.
    static func tray(for gender: InterfaceGender) -> [ToolKind] {
        switch gender {
        case .female:
            return [.retouch, .makeup, .hairstyles, .hairColors, .eyeColors, .smiles, .age, .headshots, .glasses, .emotions,
                    .hair, .gender, .reshape, .remover, .filters, .adjustments, .glow, .backgrounds, .blur, .crop]
        case .male:
            return [.retouch, .beards, .hairstyles, .hairColors, .eyeColors, .smiles, .age, .headshots, .glasses, .emotions,
                    .hair, .gender, .reshape, .remover, .filters, .adjustments, .glow, .backgrounds, .blur, .crop]
        }
    }
}

enum FilterPreset: String, CaseIterable, Codable {
    case vivid = "Vivid", warm = "Warm", cool = "Cool", chrome = "Chrome", fade = "Fade", instant = "Instant",
         process = "Process", transfer = "Transfer", mono = "Mono", noir = "Noir", tonal = "Tonal"
}

enum MakeupLook: String, CaseIterable, Codable {
    case natural = "Natural", rose = "Rose", nude = "Nude", berry = "Berry", glam = "Glam", boldRed = "Bold Red", coral = "Coral"

    var lip: RGB {
        switch self {
        case .natural: return RGB(hex: 0xC0726A)
        case .rose: return RGB(hex: 0xD0617A)
        case .nude: return RGB(hex: 0xB9806C)
        case .berry: return RGB(hex: 0x8E2A4F)
        case .glam: return RGB(hex: 0xA8323E)
        case .boldRed: return RGB(hex: 0xC4121F)
        case .coral: return RGB(hex: 0xF06A5A)
        }
    }
    var blush: RGB {
        switch self {
        case .berry, .glam: return RGB(hex: 0xD9667F)
        case .nude, .natural: return RGB(hex: 0xE09080)
        case .coral: return RGB(hex: 0xF4846C)
        default: return RGB(hex: 0xEE7A8E)
        }
    }
    var shadow: RGB? {
        switch self {
        case .glam: return RGB(hex: 0x6B3F2E)
        case .berry: return RGB(hex: 0x6E3A5C)
        case .boldRed: return RGB(hex: 0x4A3530)
        case .rose: return RGB(hex: 0xA8707A)
        default: return nil
        }
    }
}

enum HairShade: String, CaseIterable, Codable {
    case black = "Black", brown = "Brown", auburn = "Auburn", honeyBlonde = "Honey Blonde", blonde = "Blonde",
         platinum = "Platinum", red = "Red", pink = "Pink", purple = "Purple", blue = "Blue", lime = "Lime Green",
         mint = "Mint", silver = "Silver"
    var color: RGB {
        switch self {
        case .black: return RGB(hex: 0x1A1412)
        case .brown: return RGB(hex: 0x6B452A)
        case .auburn: return RGB(hex: 0x9A4522)
        case .honeyBlonde: return RGB(hex: 0xC9A15C)
        case .blonde: return RGB(hex: 0xE2C27E)
        case .platinum: return RGB(hex: 0xECE6D6)
        case .red: return RGB(hex: 0xC0241E)
        case .pink: return RGB(hex: 0xF07EB0)
        case .purple: return RGB(hex: 0x8658D0)
        case .blue: return RGB(hex: 0x2F6FE0)
        case .lime: return RGB(hex: 0x9FD82C)
        case .mint: return RGB(hex: 0x8FD9B0)
        case .silver: return RGB(hex: 0xC8CCD4)
        }
    }
}

enum ReshapeKind: String, CaseIterable, Codable {
    case slimFace = "Slim Face", biggerEyes = "Bigger Eyes", smallerNose = "Smaller Nose", fullerLips = "Fuller Lips"
}

enum GlowStyle: String, CaseIterable, Codable {
    case glow = "Glow", softFocus = "Soft Focus", dreamy = "Dreamy", golden = "Golden"
}

enum BlurStyle: String, CaseIterable, Codable {
    case lens = "Lens", strong = "Strong", motion = "Motion", zoom = "Zoom"
}

enum BackgroundStyle: String, CaseIterable, Codable {
    case white = "White", studio = "Studio", black = "Black", sky = "Sky", blush = "Blush", mint = "Mint", sunset = "Sunset"
    var colors: (RGB, RGB) {
        switch self {
        case .white: return (RGB(1, 1, 1), RGB(0.94, 0.94, 0.95))
        case .studio: return (RGB(hex: 0x8D9096), RGB(hex: 0x4B4E54))
        case .black: return (RGB(hex: 0x1B1B1D), RGB(hex: 0x050505))
        case .sky: return (RGB(hex: 0xBFE0FF), RGB(hex: 0x5E9EEA))
        case .blush: return (RGB(hex: 0xFCE1E4), RGB(hex: 0xF1A7B6))
        case .mint: return (RGB(hex: 0xDDF6EA), RGB(hex: 0x8FD3B4))
        case .sunset: return (RGB(hex: 0xFFC58A), RGB(hex: 0xE2577F))
        }
    }
}

enum RetouchMode: String, CaseIterable, Codable {
    case auto = "Auto", heal = "Heal", smooth = "Smooth", smoother = "Smoother", whiten = "Whiten", enhance = "AI Enhance"
}

enum CropAction: String, CaseIterable, Codable {
    case original = "Original", square = "Square", fourFive = "4:5", threeFour = "3:4", nineSixteen = "9:16", sixteenNine = "16:9",
         rotate = "Rotate", flip = "Flip"
    var aspect: AspectRatio? { AspectRatio(rawValue: rawValue) }
}

/// One local adjustment value set; all values in -1...1 with 0 meaning unchanged.
struct Adjustments: Equatable, Codable {
    enum Key: String, CaseIterable, Codable, Identifiable {
        case brightness = "Brightness", contrast = "Contrast", saturation = "Saturation", warmth = "Warmth",
             exposure = "Exposure", highlights = "Highlights", shadows = "Shadows", sharpness = "Sharpness", vignette = "Vignette"
        var id: String { rawValue }
        var symbol: String {
            switch self {
            case .brightness: return "sun.max"
            case .contrast: return "circle.lefthalf.filled"
            case .saturation: return "drop"
            case .warmth: return "thermometer.medium"
            case .exposure: return "plusminus.circle"
            case .highlights: return "circle.tophalf.filled"
            case .shadows: return "circle.bottomhalf.filled"
            case .sharpness: return "triangle"
            case .vignette: return "smallcircle.filled.circle"
            }
        }
    }
    var values: [Key: Double] = [:]

    subscript(_ k: Key) -> Double {
        get { values[k] ?? 0 }
        set { values[k] = min(1, max(-1, newValue)) }
    }
    var isIdentity: Bool { values.values.allSatisfy { abs($0) < 0.001 } }
}

/// A single selectable option inside a tool.
enum ToolOption: Hashable, Codable {
    case original
    case retouch(RetouchMode)
    case makeup(MakeupLook)
    case hairColor(HairShade)
    case reshape(ReshapeKind)
    case filter(FilterPreset)
    case glow(GlowStyle)
    case blur(BlurStyle)
    case background(BackgroundStyle)
    case crop(CropAction)
    case adjust(Adjustments.Key)
    case ai(effect: String, option: String)

    var title: String {
        switch self {
        case .original: return "Original"
        case .retouch(let m): return m.rawValue
        case .makeup(let m): return m.rawValue
        case .hairColor(let h): return h.rawValue
        case .reshape(let r): return r.rawValue
        case .filter(let f): return f.rawValue
        case .glow(let g): return g.rawValue
        case .blur(let b): return b.rawValue
        case .background(let b): return b.rawValue
        case .crop(let c): return c.rawValue
        case .adjust(let k): return k.rawValue
        case .ai(_, let o): return o
        }
    }

    /// Name to show on an edited photo's tile: the exact look or shade picked, or nil for
    /// options that only describe a slider or action (adjustments, crop, original).
    var labelForTile: String? {
        switch self {
        case .original, .adjust, .crop: return nil
        default: return title
        }
    }
}

enum ToolCatalog {
    /// Must match the server catalogue in server/facecard-ai/index.ts.
    static let aiOptions: [String: [String]] = [
        "beards": ["Hipster", "Shaved", "Full Beard", "Goatee", "Stubble", "Classic Beard", "Short Beard", "Beardstache", "Stache"],
        "hairstyles": ["Sleek Bun", "Butterfly Cut", "Glam Blowout", "Big Waves", "Box Braids", "High Ponytail", "French Bob",
                       "Pixie Cut", "Buzz Cut", "Curly Top", "Slick Back", "Long Hair",
                       // Afro-textured styles
                       "Waves", "High Top Fade", "Burst Fade", "Taper Fade", "Short Twists", "Locs", "Cornrows", "Afro",
                       "Short Afro", "Knotless Braids", "Boho Braids", "Honey Boho Braids", "Fulani Braids", "Bantu Knots",
                       "Passion Twists", "Faux Locs", "Silk Press", "Afro Puff", "Twist Out"],
        "smiles": ["Smile", "Big Smile", "Grin", "Neutral"],
        "emotions": ["Happy", "Surprised", "Laughing", "Serious", "Confident"],
        "age": ["Younger", "Older", "Senior"],
        "gender": ["Swap"],
        "glasses": ["Classic", "Round", "Aviator", "Sunglasses", "Cat-eye", "None"],
        // Natural eye colours and popular contact-lens shades; Hazel Green matches a reference eye.
        "eyeColors": ["Hazel Green", "Green", "Emerald", "Hazel", "Amber", "Honey", "Light Brown", "Dark Brown", "Grey",
                      "Blue Grey", "Blue", "Ice Blue", "Sapphire", "Violet"],
        "headshots": ["Studio", "Corporate", "Outdoor", "Creative"],
        "remover": ["Photobombers", "Distractions", "Text & Logos"],
        "hair": ["Volume", "Smooth", "Fuller"],
        // One AI edit per shade; AIComposite keeps the haircut, face and background. Natural shades
        // are named like store-bought box colours (Copper Brown, Caramel, Ash Blonde...).
        "hairColors": ["Lime Green", "Copper Brown", "Blonde", "Platinum", "Sandy Blonde Curls", "Honey Blonde", "Caramel", "Golden Brown",
                       "Strawberry Blonde", "Ash Blonde", "Cinnamon", "Copper", "Auburn", "Chestnut", "Mahogany",
                       "Burgundy", "Dark Chocolate", "Sun-Kissed Brunette",
                       "Brown", "Black", "Rose Gold", "Red", "Pink", "Purple", "Blue",
                       "Mint", "Silver"],
    ]

    /// Hairstyles listed first for the masculine tool set.
    static let mascStyles = ["Buzz Cut", "Waves", "Taper Fade", "Burst Fade", "High Top Fade", "Short Twists", "Curly Top",
                             "Locs", "Cornrows", "Afro", "Slick Back"]

    /// Asset names of the bundled example images for an AI option, preferred gender first.
    /// Assets are named `ai-<effect>-<option-slug>-<m|f>`.
    static func previewAssetNames(effect: String, option: String, gender: InterfaceGender) -> [String] {
        let slug = option.lowercased()
            .replacingOccurrences(of: "[^a-z0-9]+", with: "-", options: .regularExpression)
            .trimmingCharacters(in: CharacterSet(charactersIn: "-"))
        let order = gender == .male ? ["m", "f"] : ["f", "m"]
        return order.map { "ai-\(effect)-\(slug)-\($0)" }
    }

    static func options(for tool: ToolKind, gender: InterfaceGender = .female) -> [ToolOption] {
        switch tool {
        case .retouch: return [.original] + RetouchMode.allCases.map { .retouch($0) }
        case .makeup: return [.original] + MakeupLook.allCases.map { .makeup($0) }
        case .reshape: return [.original] + ReshapeKind.allCases.map { .reshape($0) }
        case .filters: return [.original] + FilterPreset.allCases.map { .filter($0) }
        case .glow: return [.original] + GlowStyle.allCases.map { .glow($0) }
        case .blur: return [.original] + BlurStyle.allCases.map { .blur($0) }
        case .backgrounds: return [.original] + BackgroundStyle.allCases.map { .background($0) }
        case .crop: return CropAction.allCases.map { .crop($0) }
        case .adjustments: return Adjustments.Key.allCases.map { .adjust($0) }
        default:
            guard let effect = tool.aiEffect else { return [] }
            var names = aiOptions[effect] ?? []
            if tool == .hairstyles {
                // Lead with the styles that suit the selected interface.
                let masc = ToolCatalog.mascStyles.filter(names.contains)
                let rest = names.filter { !masc.contains($0) }
                names = gender == .male ? masc + rest : rest + masc
            }
            return [.original] + names.map { .ai(effect: effect, option: $0) }
        }
    }
}

extension ToolOption: Identifiable {
    var id: ToolOption { self }

    var isAI: Bool { if case .ai = self { return true } else { return false } }

    /// Icon for options shown as symbols instead of thumbnails (crop & adjustments).
    var symbol: String? {
        switch self {
        case .adjust(let k): return k.symbol
        case .crop(let c):
            switch c {
            case .original: return "photo"
            case .square: return "square"
            case .fourFive: return "rectangle.portrait"
            case .threeFour: return "rectangle.portrait"
            case .nineSixteen: return "iphone"
            case .sixteenNine: return "rectangle"
            case .rotate: return "rotate.right"
            case .flip: return "arrow.left.and.right.righttriangle.left.righttriangle.right"
            }
        case .ai("remover", let name):
            switch name {
            case "Photobombers": return "person.2.slash"
            case "Distractions": return "wand.and.stars"
            default: return "textformat"
            }
        default: return nil
        }
    }
}
