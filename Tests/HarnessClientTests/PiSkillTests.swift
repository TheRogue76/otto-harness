import HarnessClient
import Testing

@Suite struct PiSkillTests {
    @Test func theSkillGoesInPisSkillsFolder() {
        #expect(PiSkill.file(home: "/Users/someone") == "/Users/someone/.pi/agent/skills/otto/SKILL.md")
    }
}
