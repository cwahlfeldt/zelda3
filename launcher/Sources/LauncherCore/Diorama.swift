import Foundation

/// The 3D look: the game's world as a small model, drawn by the shader `shaders/diorama.glslp`.
/// It is two settings, because a shader needs the OpenGL output (OpenGL ES on iOS and tvOS,
/// which `src/main.c` chooses by itself). It is not part of a style, so a change to it keeps the
/// style.
extension SettingsStore {
    static let dioramaShader = "shaders/diorama.glslp"
    static let output = SettingsSchema.setting(.graphics, "OutputMethod")
    static let shader = SettingsSchema.setting(.graphics, "Shader")

    /// The game folder has the shader. A folder from before the shader does not.
    public var hasDiorama: Bool {
        FileManager.default.fileExists(atPath: install.folder.appending(path: Self.dioramaShader).path(percentEncoded: false))
    }

    public var diorama: Bool {
        get { value(Self.output).hasPrefix("OpenGL") && value(Self.shader) == Self.dioramaShader }
        set { write(newValue ? dioramaValues : [(Self.output, defaultValue(Self.output)), (Self.shader, "")]) }
    }

    var dioramaValues: [(setting: Setting, value: String)] {
        [(Self.output, "OpenGL"), (Self.shader, Self.dioramaShader)]
    }
}

/// 120 pictures a second (`src/between.c`): the switch beside the 3D look. It is not part of a style.
extension SettingsStore {
    static let frameRate = SettingsSchema.setting(.graphics, "FrameRate")

    public var smooth: Bool {
        get { value(Self.frameRate) == "120" }
        set { set(Self.frameRate, to: newValue ? "120" : "60") }
    }
}
