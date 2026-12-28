import AppKit

// Every measure, colour, size, spring and time of the look. No other file holds a number
// for how it looks. Points; colours in sRGB.
enum Design {
    // MARK: grid (section 3)

    enum Strip {
        static let corner = 10.0, ear = 6.0
        /// The black is this wide in every state, as far on both sides of the camera. Its words begin and end this far from its ends, as those of a sheet
        /// do, and keep this away from the camera.
        static let width = 500.0, toEnd = 14.0, toCamera = 12.0
        /// So much room has the name of the limit there.
        static let limit = 72.0
        /// Only on a screen that does not say how high its menu bar is.
        static let height = 24.0
    }

    /// The ruler of a countdown hangs into the strip, which is this much higher for it.
    enum Ruler {
        static let ticks = 120, each = 30, step = 1.5, short = 5.0, tall = 8.0, up = 4.0, deep = 8.0
    }

    enum Sheet {
        static let width = 1040.0, corner = 24.0, corners = CALayerCornerCurve.continuous
        static let top = 23.0, bottom = 24.0, side = 32.0
        static let left = 544.0, right = 384.0, gutter = 48.0
        /// What stays free under the tallest sheet, and beside it on a small screen.
        static let below = 24.0, beside = 16.0
        /// Where the neck runs into the sheet.
        static let fillet = 10.0
        /// Around the sheet for its shadow.
        static let margin = 90.0
        static let fade = 28.0
    }

    /// A sheet that opened by itself: one column, running text narrower than its rows. The neck ends this far inside it.
    enum Own {
        static let width = 640.0, side = 48.0, text = 480.0, neck = 36.0
    }

    /// The black edge under a pointer that comes near.
    enum Swell {
        /// So far it comes out where the pointer touches it, half as far with the pointer at `half`, and not at all from `reach` on.
        static let height = 1.5, half = 15.0, reach = 60.0
        /// Of its bell: sigma.
        static let width = 56.0
        /// Springs, a little heavier than needed not to swing.
        static let rise = 0.46, fall = 0.78, damping = 1.1
        /// So far beside the strip the edge of the screen still answers, less and less. Without a notch: as wide as one, in the middle.
        static let beside = 200.0, middle = 185.0
        /// The haze outside of the black: how far each colour goes (sigma) and where nothing of it is left; how much light it holds back at most, cool
        /// more than warm, because the eye sees blue least; how much of the warm stays at rest; at how many heights a second half of the rest is there.
        static let warm = 4.6, cool = 2.76, ends = 15.5
        static let strength = 0.75, coolMore = 1.25, rests = 0.14, speed = 0.9
        /// So long the colours take to follow the movement, else they would change places in one picture when the pointer goes.
        static let turn = 0.06
        /// The light that it gives instead. Nobody knows what lies behind without recording the screen; 1 would be a lens over white.
        static let light = 0.8
        /// Between the points of the edge; and pictures a second. The edge moves a tenth of a pixel from one to the next.
        static let apart = 2.5, rate = 60.0
    }

    enum Space {
        static let line = 20.0, inside = 8.0, underName = 4.0, heading = 32.0, between = 20.0, hint = 16.0
        static let row = 28.0, rowText = 4.0, underRows = -4.0
        static let note = 8.0, explanation = 12.0, says = 12.0
        static let listed = 12.0
        /// The spinner stands behind the name, with this much to the state words.
        static let spinner = 6.0
        /// The bar stands out from the text on both sides.
        static let bar = 16.0, barHeight = 24.0, barCorner = 8.0
        /// So much of what is around the bar is brought into view with it.
        static let view = 24.0
    }

    /// Longer questions are 17 instead of 24.
    static let longQuestion = 76
    /// Lines of a command in the hub.
    static let commandLines = 3, unfoldedLines = 60
    /// Of an explanation under its row; of words in a field.
    static let noteLines = 3, fieldLines = 3
    static let fieldFade = 16.0
    /// Between the caret of an empty field and the grey words in it. macOS draws it `width` wide around its place, with a soft light that needs `room`.
    static let caret = (gap: 2.0, width: 2.0, room: 6.0)
    /// So many that came wait at once.
    static let waits = 5
    /// From more than `chats` on, those behind the first `chatsInFull` are one line; the same for ideas, and behind `ideasShort`
    /// such lines they are folded.
    static let chats = 5, chatsInFull = 4, ideasInFull = 4, ideasShort = 8, todayInFull = 8

    // MARK: the panel and its page of running work (build/dense/final/page.html)

    enum Panel {
        static let width = 868.0, height = 324.0, corner = 22.0, ear = 12.0
        /// From its edges to the words.
        /// `dusk`: over so many points what stands at a moving edge comes out of the dark, here and on every other sheet.
        static let dusk = 24.0, duskBehind = 78.0
        /// So far under the strip the black has its full form.
        static let grown = 54.0
        static let side = 20.0, figures = 8.0, work = 538.0, camera = 530.0, between = 16.0, open = 291.0
        /// The dark window: its left edge, the same with nothing at the left, its upper edge, how much black stays around it, and its corners, which follow the black's.
        static let window = 344.0, windowWide = 8.0, windowTop = 34.0, edge = 8.0, windowCorner = corner - edge
        static let left = 310.0, leftTop = 44.0, leftBottom = 310.0
        /// So far above the line that says what is broken the replies end.
        static let overBroken = 18.0
        /// A chat on the left: from one to the next, so that every second one is level with a row at the right, and its second line. How far the surface under it reaches, and how soon that is there.
        static let chat = 45.0, under = 17.0, lit = 45.0, litTop = 4.0, litSide = 7.0, lights = 0.1, makesRoom = 0.2
        /// A quiet chat: its line and marks, its name, its words, its time. It dims from the top: the darkest of them still has 4.5 to 1 on the glass over a white page (56 of 255).
        static let quiet = (line: 0.75, name: 0.76, words: 0.73, time: 0.92), quiets = 0.6, goes = 0.5
        static let shadow = 0.5, shadowBlur = 20.0, shadowDown = 12.0, rim = 0.17, windowRim = 0.14
        /// The black that lies on the glass, by how much is to be seen through it. The system's clear glass lets all of a white page through (255 of 255), so this
        /// alone keeps the words readable: with `clear` the weakest still have 4.5 to 1 over it.
        static let deep = 0.86, middle = 0.78, clear = 0.71
        /// Our own dark layer over the blur, and what the window is where nothing blurs.
        static let tint = NSColor(srgbRed: 40 / 255, green: 40 / 255, blue: 44 / 255, alpha: 0.8), solid = NSColor(srgbRed: 37 / 255, green: 37 / 255, blue: 40 / 255, alpha: 1)
    }

    enum Lines {
        /// From one row to the next, from a line to the top of its words; the first line and the lowest one, below which a whole row stays free before the scale.
        static let row = 18.0, up = 8.0, top = 6.0, bottom = 216.0
        /// Of the lines, of the whole page beside them, and what both gain without a left side; the minutes at the right.
        static let width = 110.0, words = 490.0, wider = 336.0, minutes = 26.0, ticks = 247.0
        /// So long is one clock for all lines. Then the fold, as a part of the width.
        static let half = 1800.0, fold = 0.24, rounds = 4
        /// Left of it the time goes on up to this moment. A chat that ended earlier than the fold ends there, and so much line it has at least, its ring with it.
        static let longest = 48 * 3600.0, least = 10.0
        /// The dots at the end: a chat's, an agent's or a command's, that of an agent without a row; how thick an open circle is.
        static let dots = (chat: 2.5, agent: 2.0, loose: 1.5), ring = 1.0
        static let thick = 1.15, thin = 1.0, thread = 0.7
        /// A pause, and all that is older than the fold: the same line, thinner and fainter. Nothing on a line is darker.
        static let pause = (thick: 0.8, light: 0.34)
        /// The thin line of a run before its first agent is out, and of a phase from where its first one was back to where its last one began.
        static let stem = 0.24
        /// The upright lines at the times: how wide, how bright, and over how many points they come and go.
        static let upright = (wide: 1.0, light: 0.1, fade: 12.0, top: -6.0, bottom: 243.0)
        /// The columns: from the minutes to the figures; from these to the words; what an agent does beside its name.
        static let apart = 16.0, behind = 8.0, beside = 16.0
        /// So near what is being done may come to the time or to the bar, where no figure stands between them.
        static let air = 6.0
        /// How full a chat's memory is: a bar that fills, over `goes` seconds when that changes.
        static let gauge = (long: 42.0, high: 3.0, track: 0.16, goes: 0.6)
        /// A chat that needs the user: the mark that stands beside every question, here on the line of "now", in the place of the dot.
        static let mark = CGSize(width: 2.5, height: 12)
        /// Between two chats besides the row, where there is room for quiet ones.
        static let between = 8.0
        /// The bend of a thread, and of one of a run, of which many stand together: how wide it is. Each of its two turns takes `turn` of that, the one out of the line less where there is no room,
        /// down to `least` for both, and `lean` it goes aside on its whole way down.
        enum Bend { static let wide = 18.0, run = 15.5, turn = 7.5, least = 12.5, lean = 3.0 }
        /// The threads of a phase: `apart` from each other, each phase's around the middle of its rows and `clear` of the next one's; the first phase begins one row under the chat's line and goes `low` below the middle of its last row, so what follows it is 1.5 points nearer. A phase that has more than fit beside its row takes further rows, a run up to `rows` below its
        /// name for up to `phases` of them; without phases they say what its `newest` agents do. `closes`: how long the others take to close up when one leaves.
        static let threads = (apart: 3.0, clear: 9.0, low: 6.0, closes: 0.5), phases = 4, rows = 8, newest = 3
        /// What left a chat's line and is back in it: at least so wide, and the newest so far before now. One begins where the one before it ends, and so far beyond that it still lies in the line.
        enum Arc { static let least = 18.0, ends = 2.7, over = 2.4, light = 0.4 }
        /// How far the outermost lie from the line of a row that they have for themselves.
        static let loft = 4.0
        /// How far that of an agent without a row lies below its chat's.
        static let under = 5.5
        /// Agents without a row share one line close under their chat's; the words of a finished chat.
        static let loose = 1, saidLines = 1
        /// The same of the one that is spread out; how long a chat that is over stands beside work.
        static let mostSaid = 3, fresh = 3600.0
        /// So long nothing happens in an agent before it lies in the bundle; how bright that is; how many chats have a thread in theirs; where threads that end as one come together.
        static let still = 180.0, bundle = (light: 0.34, dot: 0.62, most: 9, dense: 2.0, joins: 84.0)
        static let names = 90.0 ... 176.0
        static let fade = 8.0
        /// Words that change: the old ones go out, then the new ones come in.
        static let out = 0.2, come = 0.28
    }

    typealias RGB = (red: Double, green: Double, blue: Double)
    /// A result, drawn by `ResultMark`: GitHub's green on dark, also while a pack of light passes. `swell`: under the pointer.
    enum Result {
        static let color: RGB = (63, 200, 86)
        /// How far its crest rises over the line's edge, how wide the bell is, how far the green reaches; the same left of the fold, where a round is short.
        static let bell = (rise: 1.0, wide: 1.45, reach: 8.5), small = (rise: 0.62, wide: 1.1, reach: 4.5)
        /// Half its length; two stand so far apart; plain line between the newest and the dot at the end.
        static let half = 2.1, apart = 3.4, clear = 4.5, landing = 1.0, higher = 1.14, longer = 1.08, swells = 0.22
    }
    /// The beads on a line, drawn by `BeadLayer`: as high as this on a chat's line, an agent's, a thread of a run; plain line between two and around a result; seconds.
    /// They lie over their line, so they are less bright here than they look, and leave the light that runs through them room to be seen. In a run only steps of
    /// `long` seconds have one, and the present one, or the bundle falls to pieces.
    /// On a thread two that are closer than `joins` are one stretch, and one alone that is shorter is round: such small ones would read as dashes.
    enum Bead {
        static let joins = 4.0
        static let chat = 2.4, agent = 1.8, thread = 1.4, long = 20.0, gap = 0.9, away = 6.0, fork = 2.0, grows = 0.3, lets = 0.3
        typealias Colour = (red: Double, green: Double, blue: Double, alpha: Double)
        static let plain: [Beads.Shade: Colour] = [.write: (255, 255, 255, 0.68), .run: (255, 255, 255, 0.38), .read: (255, 255, 255, 0.34)]
        static let purple: [Beads.Shade: Colour] = [.write: (205, 180, 255, 0.52), .run: (195, 165, 255, 0.32), .read: (185, 150, 255, 0.2)]
    }
    /// The light that runs through a step's words, as in the Claude app: a soft slope at each side, points a second, how often it comes, and how bright the words are in
    /// its middle, behind a chat's name and on an agent's row.
    enum Glimmer { static let slope = 120.0, speed = 300.0, period = 2.6, chat = 0.93, agent = 0.86 }
    static let purple = (red: 175.0, green: 135.0, blue: 255.0), hot = (red: 228.0, green: 214.0, blue: 255.0)

    static let spinnerSize = 12.0, spinnerArm = 1.5, spinnerArms = [1.0, 0.75, 0.5]
    static let meter = 2.0, hairline = 0.5, holdLine = 2.0

    // MARK: type (section 4)

    /// size, line height, baseline in the line, weight
    static func type(_ f: Face) -> (size: Double, line: Double, baseline: Double, weight: NSFont.Weight) {
        switch f {
        case .ask: (24, 28, 23, .semibold)
        case .long: (17, 24, 18, .semibold)
        case .heading: (17, 20, 15, .semibold)
        case .name: (13, 20, 15, .semibold)
        case .strong: (13, 20, 15, .medium)
        case .text: (13, 20, 15, .regular)
        case .small: (11, 20, 15, .medium)
        case .code: (12, 20, 15, .regular)
        case .page: (12, 16, 12, .regular)
        case .pageName: (12, 16, 12, .semibold)
        case .pageFigure: (12, 16, 12, .regular)
        case .pageCode: (11, 16, 12, .regular)
        case .pageTick: (10, 12, 10, .regular)
        }
    }

    static let codeKern = -0.1
    /// Between two hyphens.
    static let hyphens = 1.6

    // MARK: the black that grows out of the notch: what came (build/moments/arrive.html) and what is asked (ask2.html, version 1)

    enum Black {
        /// Corners of the strip and of the grown black, and the ears where it leaves the screen's edge.
        static let corner = 22.0, ear = 12.0, rim = 0.17, rimPlain = 0.45
        static let shadow = 0.5, shadowBlur = (4.0, 10.0), shadowDown = (4.0, 12.0)
        /// The words on it, by weight.
        static let one = white(0.95), two = grey(0.74), three = grey(0.62)
        static let plain = (two: grey(0.9), three: grey(0.8))
        /// A held Enter: how strong it is at its strongest, how fast it lets go.
        static let lets = 0.12
        /// With less motion things come and go in place.
        static let fade = 0.16
    }

    /// A held Enter, on every sheet: the lower edge of the black gives way, and its lowest part is clear glass.
    enum Hold {
        /// How far up the glass reaches: this share of the whole black as it stands.
        /// glass"), at least `reach`, and never more than `part` of a low sheet under the strip: above it the black is pitch black.
        static let share = 0.15, reach = 22.0, part = 0.42
        /// The black thins out over more than that, so that no start of it can be pointed at: this many times the share. Where the lowest words end
        /// `level` of it is left, and under them it opens fast and softly, clear at the rim. On a low sheet the words end at most at `low` of the run.
        static let run = 1.4, low = 0.8, level = 0.76
        /// How thick the glass looks: 0 a film with a hairline of a rim, 1 a slab whose rim has a width and bends what lies behind further in.
        static let thickness = 1.0
        /// How wide the bent band of a thick glass is: its faint inner line lies this far over the edge.
        static let band = 12.0
        /// The piece of glass is this much larger than the black all round: at its very rim the system's glass turns what lies behind upside down, and
        /// that part stays outside; what is seen is only pressed together.
        static let over = 18.0
        /// The black that lies in that glass. The window has more, as words stand in it; here the slope itself keeps them dark.
        static let dark = 0.12
        /// The black grows downwards by this with the hold and draws back with the bend: room for the glass under the foot's words, which stay.
        static let grow = 12.0
        /// All else on the sheet steps back by this while Enter is held, and only the foot's words stay whole.
        /// thing you did about the dimming of the rest of the stuff"). No longer: 0.12, so that the grey words stay 4.5 to 1.
        static let dim = 0.5
        /// The main page is wide, and under its window the black is only 8 points: its edge gives way less, and over more of its width.
        static let dent = 3.0, dentArmed = 0.5, dentWide = 0.3
        /// The ground under any word, over a white page, stays as dark as this of 1: the window's own measure (56 of 255).
        static let ground = 56.0 / 255
        /// How far over the lower edge words end at the least: one line that came, and the foot of a reply.
        static let overLine = 9.0
    }

    /// One line for each that came. Points from the middle of the camera and from the strip's lower edge.
    enum Arrive {
        /// The foot of a reply that was opened from the page, if its chat can take words.
        static let answer = "Type to answer"
        /// A hand that goes to the keyboard moves the pointer a little: that is no leaving yet.
        static let slack = 6.0
        static let side = Strip.toEnd, top = 5.0, bottom = 8.0, foot = 28.0, pitch = 20.0, line = 16.0, gap = 13.0
        /// Under the box of the foot's line: its words stand as high over the lower edge as "Open Claude" on the main page. Without a foot the last line stands 16 over it.
        static let low = Panel.height - Panel.open - line
        /// The column of the times at the right.
        static let time = 62.0
        /// A long reply reaches down to here, as a part of the screen.
        static let deepest = 2.0 / 3
        /// Behind a chat's name, and what a long name leaves for its words at least.
        static let name = 6.0, words = 120.0
        static let paragraph = 8.0, heading = 2.0, item = 2.0, indent = 15.0, dash = 0.4
        static let code = 0.10, block = 0.07, blockSide = 10.0, blockTop = 7.0, inline = 4.0
        /// The words fade towards an edge they run under: above, and below beside an open row of the page; the end of a reply is that of every sheet (`Panel.dusk`). A line that opens comes out this softly.
        static let below = 20.0, above = 12.0, soft = 14.0
        static let dent = 5.2, dentArmed = 0.9, dentWide = 170.0
        /// The line beside an open reply.
        static let hair = (ink: 0.16, width: 0.5)
        static let thumb = (width: 3.0, least: 18.0, ink: 0.34, stays: 0.7)
        static let tile = 240.0
        /// So much of a reply is set. Core keeps less.
        static let longest = 400_000
    }

    /// The question in the middle. Points from the middle of the camera.
    enum Plates {
        static let width = 388.0, line = 16.0
        /// Between the parts of the first line, and under it.
        static let gap = 7.0, under = 7.0
        /// A question: how high at least, over and under its words, and how much of its answer stands at its right.
        static let head = 22.0, inside = 3.0, said = 150.0
        static let mark = (x: -10.0, inset: 4.0, width: 2.5)
        /// The numbers of a form's questions have a column of their own; its words begin where those of the answers do.
        static let number = side, beside = 16.0
        /// So much of a folder stays beside a long name.
        static let folder = 110.0
        /// An answer: around its words, between two, above the first and under the last.
        static let side = 14.0, top = 5.0, between = 3.0, first = 2.0, last = 1.0, corner = 8.0
        /// Behind the longest name of an answer. Where one is longer than this, what it means stands under it.
        static let name = 14.0, names = 150.0, tag = 12.0
        /// So many lines of a command stand there at once; and so wide a rule may be.
        static let command = 6, rule = 300.0
        static let dim = 0.62, fill = 0.06, lit = 0.17, near = 0.035, pressed = 0.075, stroke = 0.42
        /// Under a held Enter the chosen one gives way inwards by this much.
        static let squeeze = (x: 1.3, y: 0.25)
        /// The line at its foot with the room above it, and how far all of it keeps from the edges of the page.
        static let foot = 26.0, keeps = 14.0
        /// The page behind: how far out of focus, how strong, how dark.
        static let blur = 5.5, strength = 0.8, dark = 0.1, pool = (ink: 0.5, x: 80.0, y: 52.0, softX: 70.0, softY: 50.0)
        /// The words come into focus out of this.
        static let soft = 6.0
        /// The answer stands there alone for so long.
        static let stays = 0.36
        /// The names of the answers.
        static func name(of a: Double) -> NSColor { NSColor(srgbRed: 240 / 255, green: 240 / 255, blue: 248 / 255, alpha: a) }
    }

    // MARK: motion (section 9)

    struct Motion: Equatable {
        var response: Double, damping: Double
        static let open = Motion(response: 0.34, damping: 0.86), settle = Motion(response: 0.22, damping: 1)
        /// What came: a reply opens, the black goes back, it gives way under a held Enter, a text is scrolled, a line comes, one reply opens.
        static let unfold = Motion(response: 0.44, damping: 0.92), retreat = Motion(response: 0.4, damping: 1), press = Motion(response: 0.2, damping: 0.62)
        static let scroll = Motion(response: 0.34, damping: 1), arrive = Motion(response: 0.46, damping: 0.84), reply = Motion(response: 0.44, damping: 0.9), thumb = Motion(response: 0.3, damping: 1)
        /// What is asked: it comes, the other answers go, it is pressed, one question of a form opens, the chosen answer is lit.
        static let appear = Motion(response: 0.46, damping: 0.9), collapse = Motion(response: 0.32, damping: 1), squeeze = Motion(response: 0.2, damping: 0.6)
        static let turn = Motion(response: 0.36, damping: 0.92), light = Motion(response: 0.26, damping: 0.9)
    }

    enum Time {
        static let rest = 0.2, leave = 0.32
        /// So long the pointer has from the row it clicked to the reply that opened.
        static let way = 1.0
        /// So long the main page is made of what was read once, if nothing else has changed: "5m ago" may be so late.
        static let keeps = 5.0
        /// So long news waits for a movement to end.
        static let holds = 0.25
        /// So long after nobody looks any more what runs is still read, as whoever left often comes back.
        static let looks = 3.0
        /// One picture of a fast screen.
        static let picture = 1.0 / 120
        /// The second one is for a permission.
        static let dead = 0.35, deadPermission = 0.6
        /// A pointer that lies there when the sheet comes selects nothing before it moves after this long.
        static let stands = 0.45
        static let holdFrom = 0.15, hold = 0.5, holdBack = 0.2
        /// While Return is held it is asked this often whether it is really down, and longer than `blind` without an answer ends the hold: the Mac slept or
        /// hung. The end of the key may be heard this much later than it is seen.
        static let look = 0.05, blind = 0.25, heard = 0.15
        static let toast = 1.8
        /// So long nobody has typed before a sheet takes the keyboard by itself.
        static let pause = 2.0
        /// Whether a short Return over a line could be passed on. macOS is asked that at most so often, as each time takes 5 ms.
        static let asks = 1.0
        /// Whoever has not touched the Mac for so long may not be there to read what came. A touch of the pointer says at once that they are back; for one that only
        /// presses keys the time of the last touch is looked at every `near`. All else that waits for them looks every `again`.
        static let here = 10.0, again = 10.0, near = 1.0
        /// Waking up and unlocking come as two events, and the screen takes a moment for both: so long it has been open before what waits is shown again. What
        /// is only read so long after that, and is older, belongs to it.
        static let opens = 1.0, late = 10.0
        /// So long after a change of the screens macOS may still have said something old about them.
        static let screens = 0.5
        /// How often it is looked whether a film or a game still has the screen.
        static let film = 2.0
        /// How often the main thread is asked whether it still runs, and how long it may say nothing before the app ends itself.
        static let pulse = 2.0, hangs = 10.0
        /// The first seconds of a countdown, in which the strip says how to hold it.
        static let offers = 8
        /// How long an answer stands before its sheet closes; a permission cannot be taken back.
        static let answered = 0.9, answeredPermission = 2.0
        /// So long after its address was opened, a chat of the Claude app has the focus.
        static let arrives = 1.5
        static let gone = 0.08, fade = 0.12, words = 0.16, arrive = 0.2
        static let turn = 1.2, turnReduced = 3.6
    }
    /// The first shape on opening, and how far the shoulders still have to go when the sheet comes down.
    static let sill = 20.0, shoulders = 0.6
    /// On the way back they leave at this part of the height.
    static let shouldersBack = 0.5
    static let deadBar = 0.45

    // MARK: material and colour (section 8)

    struct Look {
        var ink, second, third, accent, bar, track, rule: NSColor
        var ground: [NSColor]
        var edge: NSColor, shadow: Double
        var paper: NSColor?
        /// A thin light along the top edge inside.
        var topLight: NSColor?
        /// Blurs what is behind the sheet.
        var isGlass = false
        /// The sheet hangs this much under the strip; then it has no neck.
        var gap = 0.0
    }
    static let shadowDown = 18.0, shadowBlur = 25.0
    /// The ground is plain black for so long before it gets lighter.
    static let blackFor = 24.0

    /// On the strip: black hardware in every material.
    static let strip = { var l = look(.blend); (l.ink, l.second, l.third) = (Black.one, Black.two, Black.three); return l }()

    static func look(_ m: Material) -> Look {
        switch m {
        case .blend:
            Look(ink: rgb(0xF4F3EF), second: rgb(0xADABA4), third: rgb(0x8F8D87), accent: rgb(0xE38A6B), bar: white(0.15), track: white(0.16), rule: white(0.20),
                 ground: [rgb(0x000000), rgb(0x0C0B0A)], edge: white(0.11), shadow: 0.45)
        case .glass:
            // rgba(8,8,9,.88) under a white veil of 3%
            Look(ink: rgb(0xF4F3EF), second: rgb(0xB9B7B0), third: rgb(0xB2B0A9), accent: rgb(0xEC9879), bar: white(0.15), track: white(0.16), rule: white(0.20),
                 ground: [NSColor(srgbRed: 0.0651, green: 0.0651, blue: 0.0689, alpha: 0.8836)], edge: white(0.16), shadow: 0.40,
                 paper: NSColor(srgbRed: 2 / 255, green: 2 / 255, blue: 3 / 255, alpha: 0.6), topLight: white(0.08), isGlass: true)
        case .light:
            Look(ink: rgb(0x201F1D), second: rgb(0x55534E), third: rgb(0x5E5C56), accent: rgb(0xA03F1C), bar: black(0.115), track: black(0.13), rule: black(0.22),
                 ground: [rgb(0xF6F5F2, 0.92)], edge: black(0.14), shadow: 0.20, paper: rgb(0xFDFCFA), isGlass: true, gap: 8)
        }
    }

    private static func rgb(_ hex: Int, _ alpha: Double = 1) -> NSColor {
        NSColor(srgbRed: Double(hex >> 16 & 255) / 255, green: Double(hex >> 8 & 255) / 255, blue: Double(hex & 255) / 255, alpha: alpha)
    }
    private static func grey(_ a: Double) -> NSColor { NSColor(srgbRed: 235 / 255, green: 235 / 255, blue: 245 / 255, alpha: a) }
    private static func white(_ a: Double) -> NSColor { NSColor(srgbRed: 1, green: 1, blue: 1, alpha: a) }
    private static func black(_ a: Double) -> NSColor { NSColor(srgbRed: 0, green: 0, blue: 0, alpha: a) }
}

/// Three ways to make the surface; `blend` is where the app starts (`look.material`).
enum Material: String, CaseIterable { case blend, glass, light }

/// How much is seen through the glass of the main page. The user's pick; `"look": {"glass": "clear"}` in the config.
enum Sight: String, CaseIterable, Sendable {
    case deep, middle, clear
    static let start = Self.clear
    /// A quiet chat: through the clear glass a white page is brighter, so there its small words are, too.
    var quiet: (line: Double, name: Double, words: Double, time: Double) { let q = Design.Panel.quiet; return self == .clear ? (q.line, q.name, 0.88, 1) : q }
    /// The words that are brighter for this glass lie on black behind a question, out of focus: there they are as strong as on any other.
    var behind: Double { let q = Design.Panel.quiet; return min(q.words / quiet.words, q.time / quiet.time) }
    var black: Double { [.deep: Design.Panel.deep, .middle: Design.Panel.middle, .clear: Design.Panel.clear][self]! }
}

/// ask: what is asked of the user. long: a long question. heading, name, strong (rows, statements), text, small (states,
/// what Return does), code (commands only). Those of the panel and of the black: page, pageName, pageFigure (what asks for a look), pageCode, pageTick (the clock).
enum Face: CaseIterable { case ask, long, heading, name, strong, text, small, code, page, pageName, pageFigure, pageCode, pageTick }

enum Ink { case ink, second, third, accent }

extension Design.Look {
    /// The bar without anything shining through: for what is carried over other lines.
    var plate: NSColor {
        let a = bar.alphaComponent, under = ground.last!, on = bar.redComponent
        func mix(_ x: CGFloat) -> CGFloat { x * (1 - a) + on * a }
        return NSColor(srgbRed: mix(under.redComponent), green: mix(under.greenComponent), blue: mix(under.blueComponent), alpha: 1)
    }
    func color(_ i: Ink) -> NSColor {
        switch i { case .ink: ink; case .second: second; case .third: third; case .accent: accent }
    }
}
