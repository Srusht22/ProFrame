# Versions

Every version pushed to GitHub is written here in plain words, newest first,
each with a link to exactly that version, so any of them can be gone back to.

## Going back to an older version

- **Ask for it**: "go back to v1.0.0" is enough.
- **Look at it on GitHub**: press the link beside the version below.
- **By hand**: `git revert --no-edit 70c98cf..S.branch`, then push. That
  puts version 1.0.0 back as a new step and loses nothing: the newer one is
  still there at its own link.

What people saved with an older version is read by every newer one.
**The other way round has one limit:** a version before 1.11.0 cannot read what
was saved by 1.11.0 or later. Going back to one shows the customers and designs
as they were on the day that device moved to 1.11.0. Going forward again shows
the newer work again, but not what was done while on the old version. So copy
anything important before going back that far.

## v1.12.0 — 25 December 2026

[This version on GitHub](https://github.com/Srusht22/ProFrame/tree/f8216f8096592091531c7ff7e5aec05a6e0a3d78) (`f8216f8`)

**The whole design can be seen in 3D on a phone, and the first logo is back.**

- On a phone nothing stands over the 3D design any more. The five bars and
  boxes that covered it are gone from the picture.
- They are all behind one button, **View**, above the design: how it looks,
  where to look from, perspective or orthographic, and reset. Press one and
  the list goes away, so the design is seen at once.
- With **More** on, the depth, the profile and the other views are in the same
  list, so the design keeps its full size.
- One finger turns the design, two fingers bring it closer. The small frame
  button shows all of it again.
- On a tablet and a laptop nothing moved.
- The first logo is back: the white frame with the cream open door, on the
  loading page and the welcome page. The opening animation with the door, the
  window and the sliding panel is back too.
- The app's icon and the browser tab now show the same logo.
- To have the other logo again, go back to v1.11.0.

## v1.11.0 — 25 December 2026

[This version on GitHub](https://github.com/Srusht22/ProFrame/tree/e950064728ad500d3c596d7f30921639e8c32fc7) (`e950064`)

**Room for many more designs, and ready to save every design on the server.**

- **A device no longer fills up.** It used to hold only about 70 full designs.
  Now it has far more room. What you already had is moved over by itself the
  first time you open the app.
- **The app tells you if something was not saved.** A red line at the top says
  so, with a **Try again** button. Before, it said nothing.
- **Designs take much less space.** The drawn lines look the same and nothing
  is left out.

When the online database is switched on (it is not yet):

- Every design, customer and price is saved on the server as you work, and
  shows on your phone, laptop and iPad with the same account.
- A change made on one device shows on the others within about 20 seconds.
- With no internet you can go on working. The app says how many changes are
  waiting and sends them by itself.
- If one design is changed on two devices at once, both are kept.
- A factory with thousands of designs opens quickly, and the server keeps the
  last three versions of each design rather than every one.

## v1.10.0 — 25 December 2026

[This version on GitHub](https://github.com/Srusht22/ProFrame/tree/d3d3662beaea584bf1ff71c753c711850294e14c) (`d3d3662`)

**A new CAD drawing, like an architect's, and a new 3D, like a product photo.**

CAD:

- The frame, bars, panels and handles are shown in their real colours.
- Glass, frosted glass and tinted glass are easy to tell apart. Small shadows
  show how deep each part sits.
- New lettering. The full width and height stand out, and small sizes are
  quieter. The dashed opening lines no longer cross the words.
- **Drawing sheet** is a new button on the CAD page. It puts the whole design
  on one page: the front, a cut from above that shows how each door opens, a
  cut from the side, and a box with your workshop's name, the customer, the
  size, the material, the colour, the date and the scale. You can save it as a
  picture.

3D:

- The model is now drawn by the phone's or computer's graphics chip, with
  soft shadows, real reflections in the glass and round, shiny handles.
- **Angle**: one tap to look from a corner, the front, the back, above,
  isometric, or close to the handle.
- A white door now stands out from the background.
- Handles and locks sit in the middle of the door's edge piece. Before, half
  of the plate was hidden inside the frame.
- On a device without a graphics chip the 3D looks as it did before.

Your designs, sizes and prices are not changed. An older version shows the
same designs with its older look.

## v1.9.0 — 25 December 2026

[This version on GitHub](https://github.com/Srusht22/ProFrame/tree/f75de9e2aeda84542e508f007996952d8b46b186) (`f75de9e`)

**You choose how each part is priced, and every page has a menu.**

- **Menu**: a button with three lines at the top of every page. It opens a
  list with an icon for each page: customers, new design, new customer, how
  prices are calculated, factory prices, default measurements.
- **How prices are calculated** is a new page. Press PVC, aluminium, panel,
  glass, hinges, handles, locks, labour or any other part. Choose how you
  count it and write its price. An example under the price shows what it
  comes to.
- PVC and aluminium can be counted in different ways, even in one design. So
  can hinges, handles and locks: by the piece, one set for each opening, one
  price for a design, or included in another price.
- Every way keeps its own price, so changing back does not lose it. Only the
  owner can change them.

A price list you do not change is exactly as it was. In version 1.8.0 or
older, a hinge, handle, lock, PVC or aluminium with a way of its own is
counted the usual way again until you come back to this version.

## v1.8.0 — 24 December 2026

[This version on GitHub](https://github.com/Srusht22/ProFrame/tree/66aa90148b8ebc9c50a6f9807f41859a67d4c570) (`66aa901`)

**On a photo you can now say which part opens, and what is in it.**

- **Line**: draw a line inside the place you marked. It is straightened and
  finished for you, as on the drawing. The photo comes closer by itself so
  your finger has room; a button shows the whole photo again.
- **Opening**: tap the part that opens and choose how. If lines cross it, drag
  your finger over all of it, and those lines are inside the opening. A line
  you draw inside the opening belongs to the opening.
- Tap any part to say if it opens, glass or panel and its colour, a door or a
  window, and the handle.
- Drag a line to move it, or take it away with Remove. Undo works for all of
  it.
- **See my design in the photo** shows what you marked, standing in the wall,
  before it is on your sheet.
- **Use in my design** draws all of it on your sheet. If your sheet already
  has a drawing, the app asks: only the sizes, or draw it again from the
  photo.

If you go back to an older version, it shows the photo, the place and the
sizes, but not the lines and parts marked inside.

## v1.7.0 — 24 December 2026

[This version on GitHub](https://github.com/Srusht22/ProFrame/tree/da2cc7bc3f508768f3dce231758aec98acb394ab) (`da2cc7b`)

**Each factory counts its prices its own way.**

- Factory defaults → Default prices has a new card at the top: **How this
  factory counts**. Choose the ready way that is closest to yours:
  each part by its own measure (as before), everything by square metre,
  everything by metre, one price for a square metre with everything in it, or
  one price for each door or window.
- **Change each part** sets every part on its own: the frame and lines, the
  opening profile, the panel, the glass, the handles, the sliding track and
  the labour — by metre, by square metre, by piece, one fixed price, or
  included in another price. They can be mixed in one design.
- The app measures it all from the drawing. You only write the prices.
- Each way keeps its own prices. A price for a metre never becomes a price
  for a square metre, and if you change back the old prices are still there.
- Until you choose another way, nothing changes: every price is what it was.
  Old quotations stay as they were.
- Repaired: in Kurdish, a price and its unit were in the wrong order in the
  factory's prices, and two buttons did not fit on a small phone.

If you go back to an older version after choosing another way, that version
counts each part by its own measure, as it always did, and cannot open a
quotation made with one price for the whole door or window.

## v1.6.0 — 24 December 2026

[This version on GitHub](https://github.com/Srusht22/ProFrame/tree/f9b9a835ba5a79d830091aec48a7b608c187701e) (`f9b9a83`)

**A camera for the place, and better colours on the drawing.**

- A camera icon in every design. Take a photo of the place where the door or
  window goes, or choose one from the phone.
- Drag once to mark the place. Labels for its width and height come by
  themselves, ready to write the numbers in. Each corner can be moved exactly,
  with a magnifier beside the finger.
- Measure anything else on the photo with a line, write notes on it, and say
  which way the door or window opens.
- **Use in my design** draws the place on an empty sheet with those sizes, or
  puts the sizes into a design already drawn.
- **See my design in the photo** shows the design standing in its real place.
- Photos stay on the device they were taken with.
- No more purple: how a part opens is shown in green.
- No more beige: a panel is drawn in the colour chosen for it.

## v1.5.0 — 24 December 2026

[This version on GitHub](https://github.com/Srusht22/ProFrame/tree/0f8477ad9a449fbbc660301a0ac7059c440211b3) (`0f8477a`)

**A new bar at the very top of a design, and an icon for the customer's other
designs.**

- The button to the customer's other designs is an icon now, three lines, in
  the top corner, above the measurements and above Draw, CAD and 3D.
- The top bar holds the most important things: that icon, back, the design's
  name with the customer's name under it, the price and Save.
- On a phone or a tablet, the line of tools is under it: the measurements, Edit
  and Undo, with the rest under More. A laptop has room for all of it on one
  bar.
- Draw, CAD and 3D have the room they need: their names are no longer cut off.
- Repaired: a phone kept the icons of the version before, so an icon that was
  new was not shown at all. That is why the three lines could not be seen.

## v1.4.1 — 24 December 2026

[This version on GitHub](https://github.com/Srusht22/ProFrame/tree/f8a015a0e018926e426822d2cbefc3ba2c14cda2) (`f8a015a`)

**The button to a customer's other designs is easy to find now.**

- Inside a design, the button beside Draw that opens the customer's other
  designs was three thin lines. It is now a filled green button with its name
  on it: Designs, or دیزاینەکان in Kurdish.
- What it opens is the same: all of that customer's designs with their
  pictures, to go from one to another.

## v1.4.0 — 24 December 2026

[This version on GitHub](https://github.com/Srusht22/ProFrame/tree/e4e8cf54ddf0b8ebdfa1374af83c726f5c91bdcf) (`e4e8cf5`)

**A new logo: the measuring tool, the door and the window, and the drill.**

- The logo is now a calliper — the tool that measures — in pearl white, holding
  a door and a window in rose gold between its jaws, with a drill bit at its end.
  It is idea D from the logo sheet, in colour 4, Pearl and Rose.
- While the page loads it is put together part by part: the measuring tool
  slides in, its marks are cut along it one by one, its jaw closes, the door's
  frame comes up and the door opens, the window drops in, and the drill bit
  turns in last.
- In the app the same logo then shows how it works: the jaw slides out and
  closes again, the door opens wide, the window tilts and the bit turns. The
  fine lines round the workshop's name are rose gold to match.
- It is also on the welcome page, in the browser tab and in the app's icon.
- To have the logo before this one, go back to v1.3.0.

## v1.3.0 — 24 December 2026

[This version on GitHub](https://github.com/Srusht22/ProFrame/tree/aeca30ada0c98ef88442e1db1871eadfece102c3) (`aeca30a`)

**A new logo, and it builds itself while the page loads.**

- The logo is now a drill press standing over a frame with a door, a window
  and a sliding panel in it, and a hand drill working on its side, in gold on
  the deep green.
- While the page loads it is put together part by part: the base, the
  column, the head and its wheel, the frame, the door, the window, the
  sliding panel, and then the two drills come in and touch the frame. A light
  runs round it on a fine ring until the app is ready.
- The same logo then moves up on its own, its door opens, its window tilts
  and its panel slides, and the workshop's name comes in under it.
- It is also on the welcome page, in the browser tab and in the app's icon.
- Opened again later, the same plays quicker. A press goes straight on.

## v1.2.0 — 24 December 2026

[This version on GitHub](https://github.com/Srusht22/ProFrame/tree/e27bdd1fc9669b1ec367f250b30e144ef34e8d7e) (`e27bdd1`)

**From one design to another of the same customer.**

- Inside a design there is a menu button (☰) at the top corner. It opens a
  menu over the work with every design of that customer, each with its
  picture; press one to go straight to it.
- The design being left is saved first. The one open now is marked.
- The same menu has the customer's page, all customers, **New Design** and a
  search by name.

## v1.1.2 — 24 December 2026

[This version on GitHub](https://github.com/Srusht22/ProFrame/tree/32f6ba5ac1ffe3c15dbc58b4bd4c3cca8939571d) (`32f6ba5`)

**A new design on the welcome page, and no more old black screen.**

- The sloped design on the welcome page is new: the glass front of a house
  under a pitched roof, with a pair of doors opening in the middle.
- Phones are told not to keep a copy of the opening page, so the black and
  orange loading screen of an older version does not come back.
- In 3D, the black rubber round the glass is no longer drawn over an upright
  that stands in front of it.

## v1.1.1 — 24 December 2026

[This version on GitHub](https://github.com/Srusht22/ProFrame/tree/56d965a5aed51512101fb26792d8e73d60fe40c8) (`56d965a`)

**The welcome page in ProFrame's own colours.**

- The welcome page is the app's deep green and cream. The orange and black
  are gone, from the page, its buttons, the pen that draws the designs, the
  mark and the screen shown while the app loads.
- The sizes on the welcome page's designs are cream, no longer blue, and the
  designs themselves are white and cream.
- **Sign in** and **Sign up** open in the app's own look, light or dark as it
  is set.
- On the technical drawing a size not given yet (`?`) is deep green instead
  of orange, and cream in the dark appearance.
- Parts flying in on the welcome page no longer pass over the buttons.

## v1.1.0 — 24 December 2026

[This version on GitHub](https://github.com/Srusht22/ProFrame/tree/07c7c400aa6998abfac72a37bb467d42314bf878) (`07c7c40`)

**A new look, a welcome page, and a faster app.**

- **3D**: a studio with a soft glow behind the model, a polished floor that
  reflects it, brighter glass with a slanting sheen, and a camera that glides
  between views instead of jumping. The buttons float in rounded bars.
- **Technical drawing (CAD)**: rounded colour chips for the sizes with a dot
  at each end — blue for the overall size, violet for openings, green for the
  divisions inside a part, slate for the daylight — a dotted sheet, glass
  that shines, and panels with their colour shown as a dot beside the name.
- **Welcome page**, the first time the app is opened: a door, a window, a
  sliding set, a door and window together and a window under a stair, each
  drawn by a pen, put together part by part and opened. Below them **Sign
  in**, **Sign up** and, for now, **Test the app**, which opens the app with
  no account. It can be seen again from the account button.
- **Faster**: the 3D model is drawn about four times faster while it is
  turned; the web app is built with WebAssembly for browsers that can run it;
  something is on the screen at once while the app loads; and the opening
  animation plays in full only the first time (2.6 seconds after that, and a
  tap skips it).
- Accounts are still not switched on: Sign in and Sign up say so, and send
  and keep nothing.

## v1.0.0 — before this list began

[This version on GitHub](https://github.com/Srusht22/ProFrame/tree/70c98cfa02dae98200e4d80542c5b87b1434821b) (`70c98cf`)

Everything up to and including one Edit button in place of the two icons:
drawing, technical drawing and 3D, customers and designs, prices, payments
and quotations, English and Central Kurdish, and accounts ready to be
switched on.
