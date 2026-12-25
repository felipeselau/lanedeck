struct IconPalette {
    let accent: UInt32
    let tile: UInt32
    let light: UInt32
    let dark: UInt32

    var entries: [(name: String, hex: UInt32)] { [("Destaque", accent), ("Base", tile), ("Claro", light), ("Escuro", dark)] }
}

extension AppIcon {
    nonisolated var palette: IconPalette {
        switch self {
        case .ahead: IconPalette(accent: 0x3D7BE8, tile: 0x10275A, light: 0xEEF3FB, dark: 0x0B1326)
        case .bend: IconPalette(accent: 0xD0453C, tile: 0x9C2230, light: 0xF8F2F0, dark: 0x1F1214)
        case .approach: IconPalette(accent: 0xF79A1E, tile: 0x24272D, light: 0xF3F2EF, dark: 0x17181B)
        }
    }
}
