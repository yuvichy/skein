import AppKit

// The tool for pictures and measurements. Of the window code it has only the glass (window/Glass.swift), and the one window it makes for that
// (Render.swift, `Unseen`) cannot be brought to the screen.
let arguments = Array(CommandLine.arguments.dropFirst())
switch arguments.first {
case "--near": try Near.main(Array(arguments.dropFirst()))
case "--render": try Render.main(Array(arguments.dropFirst()))
case "--page" where arguments.count > 2: try Film.main(Array(arguments.dropFirst()))
case "--story" where arguments.count > 2: try Story.main(Array(arguments.dropFirst()))
case "--cost": Cost.main(Array(arguments.dropFirst()))
case "--live": Live.main(Array(arguments.dropFirst()))
case "--play": Live.play(Array(arguments.dropFirst()))
default:
    print("hub-lab --cost [real]")
    print("hub-lab --live SOCKET FOLDER")
    print("hub-lab --play HOME [--autopilot STAND-IN] [--claude STAND-IN]")
    print("hub-lab --story PAGES.json OUT.mp4 [--scale 1.25] [--backdrop PNG] [--sight deep|middle|clear] [--seconds N] [--still MS] [--hold PRESS[-RELEASE],...]")
    print("hub-lab --near notch|monitor|SCENE GROUND X,Y,W,H SCALE MS[,MS] OUT-FOLDER [--still] [--rest MS]")
    print("hub-lab --render SCENE OUT.png [--material blend|glass|light] [--bar KEY] [--at SECONDS] [--close SECONDS] [--hold PRESS[-RELEASE]] [--screen W,H] [--scale 1] [--reduced] [--plain] [--backdrop PNG] [--sight deep|middle|clear] [--measures JSON] [--content JSON] [--crop X,Y,W,H]")
    print("hub-lab --page INPUT.json OUT.png|OUT.mp4 [--scale 1|2] [--backdrop PNG] [--material glass|blur|solid] [--sight deep|middle|clear] [--bar KEY] [--seconds N] [--opens] [--still] [--zoom X,Y,W,H] [--words JSON] [--bare]")
    exit(2)
}
