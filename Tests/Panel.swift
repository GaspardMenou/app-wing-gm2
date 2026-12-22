// From project root with Swift 6, using the same Linux stubs as Reconnect.swift:
// { echo 'import Foundation'; sed -n '/^enum DeskLine {/,/^}/p' Wing.swiftpm/Link.swift; cat Tests/Panel.swift; } | swiftc -frontend -interpret -
func preview(_ tokens: [String]) -> String {
    tokens.reduce("") { DeskLine.preview($1, $0) }
}
assert(preview(["Fixture","1","2","Thru","1","6","At","5","0"]) == "Fixture 12 Thru 16 At 50")
assert(preview(["At","At"]) == "At 100")
assert(preview(["Fixture","1","At","At"]) == "Fixture 1 At 100")
assert(preview(["Assign","Assign"]) == "Label")
assert(preview(["Assign","Assign","Assign"]) == "Appearance")
assert(preview(["Assign","Assign","Assign","Assign"]) == "Assign")
assert(preview(["Time","Time"]) == "Delay")
assert(preview(["Goto","Goto"]) == "Load")
assert(preview(["+","+" ]) == "At + 10")
assert(DeskLine.validName("Contre été 2"))
assert(!DeskLine.validName("A\"; Off"))
assert(DeskLine.editor(DeskLine.targeting("Group","2",after:"Label")))
assert(DeskLine.editor(DeskLine.targeting("Preset","3.2",after:"Appearance Preset")))
assert(!DeskLine.editor("Label Group 2 Thru 4"))
assert(DeskLine.targeting("Exec","2.3",after:"Assign Sequence 1") == "Assign Sequence 1 At Exec 2.3")
assert(DeskLine.validEdit("Assign Sequence 2 At Exec 1.1"))
assert(!DeskLine.validEdit("Delete Show"))
assert(!DeskLine.validEdit("Delete Group 1 Thru 3"))
print("Raccourcis, cibles et éditions OK")
