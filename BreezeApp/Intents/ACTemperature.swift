import AppIntents

/// App Shortcut 的口令不能直接插入 Double。rawValue 以半度计，覆盖 16–32°C。
enum ACTemperature: Int, AppEnum {
    case degrees16 = 32
    case degrees16Half = 33
    case degrees17 = 34
    case degrees17Half = 35
    case degrees18 = 36
    case degrees18Half = 37
    case degrees19 = 38
    case degrees19Half = 39
    case degrees20 = 40
    case degrees20Half = 41
    case degrees21 = 42
    case degrees21Half = 43
    case degrees22 = 44
    case degrees22Half = 45
    case degrees23 = 46
    case degrees23Half = 47
    case degrees24 = 48
    case degrees24Half = 49
    case degrees25 = 50
    case degrees25Half = 51
    case degrees26 = 52
    case degrees26Half = 53
    case degrees27 = 54
    case degrees27Half = 55
    case degrees28 = 56
    case degrees28Half = 57
    case degrees29 = 58
    case degrees29Half = 59
    case degrees30 = 60
    case degrees30Half = 61
    case degrees31 = 62
    case degrees31Half = 63
    case degrees32 = 64

    var celsius: Double { Double(rawValue) / 2 }

    static let typeDisplayRepresentation = TypeDisplayRepresentation(name: "设定温度")
    static let caseDisplayRepresentations: [ACTemperature: DisplayRepresentation] = [
        .degrees16: "16度",
        .degrees16Half: .init(title: "16.5度", synonyms: ["16度半"]),
        .degrees17: "17度",
        .degrees17Half: .init(title: "17.5度", synonyms: ["17度半"]),
        .degrees18: "18度",
        .degrees18Half: .init(title: "18.5度", synonyms: ["18度半"]),
        .degrees19: "19度",
        .degrees19Half: .init(title: "19.5度", synonyms: ["19度半"]),
        .degrees20: "20度",
        .degrees20Half: .init(title: "20.5度", synonyms: ["20度半"]),
        .degrees21: "21度",
        .degrees21Half: .init(title: "21.5度", synonyms: ["21度半"]),
        .degrees22: "22度",
        .degrees22Half: .init(title: "22.5度", synonyms: ["22度半"]),
        .degrees23: "23度",
        .degrees23Half: .init(title: "23.5度", synonyms: ["23度半"]),
        .degrees24: "24度",
        .degrees24Half: .init(title: "24.5度", synonyms: ["24度半"]),
        .degrees25: "25度",
        .degrees25Half: .init(title: "25.5度", synonyms: ["25度半"]),
        .degrees26: "26度",
        .degrees26Half: .init(title: "26.5度", synonyms: ["26度半"]),
        .degrees27: "27度",
        .degrees27Half: .init(title: "27.5度", synonyms: ["27度半"]),
        .degrees28: "28度",
        .degrees28Half: .init(title: "28.5度", synonyms: ["28度半"]),
        .degrees29: "29度",
        .degrees29Half: .init(title: "29.5度", synonyms: ["29度半"]),
        .degrees30: "30度",
        .degrees30Half: .init(title: "30.5度", synonyms: ["30度半"]),
        .degrees31: "31度",
        .degrees31Half: .init(title: "31.5度", synonyms: ["31度半"]),
        .degrees32: "32度",
    ]
}
