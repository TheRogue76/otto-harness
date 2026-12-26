import Foundation
import HarnessProtocol

/// The agent skill in pi's skills folder, where `setup pi` writes it.
public enum PiSkill {
    /// pi's skills folder under `home`.
    public static func skillsDirectory(home: String) -> String {
        "\(home)/.pi/agent/skills"
    }

    /// The SKILL.md that `setup pi` writes.
    public static func file(home: String) -> String {
        "\(skillsDirectory(home: home))/\(HarnessProduct.skillName)/SKILL.md"
    }
}
