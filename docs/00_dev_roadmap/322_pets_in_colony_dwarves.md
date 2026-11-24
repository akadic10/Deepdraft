# 322 — Pets in Colony dwarves

**Status (2026-11-23):** built and unplayed. Colony dwarves has sections, a tab each along its top: Dwarves, Pets
and a planned Livestock. The Livestock section itself waits for livestock (`00_todo.md`).

From the owner (2026-11-23), after the three cats: "we have a screen to manage dwarves, i think we might need a
section for pets and then even a section for the upcoming livestock".

## What it is

- **Tabs along the top** of Colony dwarves: Dwarves 3, Pets 1, and Livestock, dimmed under a hay Planned tag.
  Each tab has its picture and its word, and counts what it lists once there is something to count. The shown
  tab is the family block.
- **Dwarves** is the window as it was: the filters, the search, the Details card, the Overview and Work views.
- **Pets** lists every pet the colony has, a row each, with the Details card for the selected one at the left:
  - the row: the pet's own picture, its name over what kind it is ("Toast", "Ginger cat"), how hungry it is as
    a tag (moss Fed, hay Hungry, rust Famished), what it is doing, its person with how well they know each
    other ("Skalorn", "Best friend"; before it has one, "None yet" over "Getting to know Thorgrim"), and Locate;
  - the card: a still of the pet as it is now, its name, what kind it is, who it likes best, the dwarves it
    knows as tags, Follow and Rename.
- **Livestock** opens nothing yet. Its hover says: "Livestock is planned. Animal keeping is not available yet."
- **The band names the section:** "Colony dwarves" or "Colony pets". The window is one size on either, and it
  opens on Dwarves.

Pictures of the real window in a new world, at 1280×720, 1920×1080 and the room 150% leaves on 7680×2160:
`tmp/proposals_20261111/pets_roster/sheet.png`.

## How it is built

- **The sections are data:** `sections` in `data/ui/dwarf_roster.json` (id, word, the band's title, picture,
  hover, `planned`), read by `UIRegistry.get_roster_sections()`. Livestock becomes a section by dropping its
  `planned`, giving it a `title` and a page.
- **`DwarfRosterPanel`** holds the tab strip and shows one page: its own dwarves' page or `PetRosterPage`.
  `show_section(id)` swaps the page, the band's title and the card the explorer hosts on, and selects the
  section's first row when nothing of its own is selected.
- **`PetRosterPage`** is the Pets section. It reads `WildlifeManager.pets()` and, for each, `pet_summary(cat)`:
  the pet's own words for its name, kind, picture, activity, appetite with its tag tone, its person and who it
  knows. The tones are tables in `animal_words.json` (`appetite_tone`, `bond_tone`), beside the words.
- **One Details card, two subjects.** `RosterDetailsCard` has the layout (it was `DwarfDetailsCard`'s);
  `DwarfDetailsCard` and `PetDetailsCard` extend it and say what they show (`hosts`), their buttons, how the
  portrait is drawn and how the subject's data reads.
- **The explorer hosts by asking the card.** `ObjectExplorerController.set_inspector_host(card)` replaces
  `set_dwarf_inspector_host`: a selection the card `hosts` shows on it, anything else in the compact panel, and
  what a card showed is let go when the card goes (a section change, the window closing). A pet's explorer data
  carries its summary as `pet`, which is what the pet's card hosts.
- **`RosterParts`** has the pieces both pages build from: the clipped label, the margin, the list row and its
  line, the picture's rectangle and the status tag.
- **More cats need nothing here:** a second pet in `WildlifeManager.pets()` gets its row, and the tab and the
  footer count it (`PetRosterTest` adds one).

## Decisions of mine

The owner asked for the sections; these are what building them settled without the owner.

1. **Tabs in the same window,** not a window of its own and not groups in one long list. The owner's word was
   "a section"; pets and livestock want their own columns, which one list cannot give; and the genre's own
   answer is the same (Dwarf Fortress lists Citizens and Pets/Livestock as tabs of one screen). A window of its
   own would need a fifth and a sixth entry on Colony's page.
2. **Livestock shows today, dimmed under a Planned tag,** as Trade does among Colony's entries and Animal
   pasture among the zones. It opens nothing. Hiding it until livestock exists is one line of data.
3. **The band says "Colony pets"** while Pets shows. Colony's entry stays "Dwarves", and its hover now adds "and
   the colony's pets". There is no Pets entry on Colony's page.
4. **The window opens on Dwarves every time,** as the entry that opens it says, whatever it showed last. Labor
   shows the dwarves' Work view from either section.
5. **Pets has no filters, search or Work view.** A handful of pets needs none, and nothing about a pet is set
   by the player but its name.
6. **Appetite is a tag in three tones,** not a bar: the cat has three states and the game says them in words.
7. **A bond's tag is moss for a Friend or Best friend and hay for an Acquaintance.** The card shows the four it
   knows best and counts the rest ("and 2 more", named on that tag's hover).
8. **The card's picture is a still of the whole pet,** turned to face out of the tile, as it stood when it was
   picked: it shows the coat, which the head picture on the row does not.
9. **Follow is the card's main action,** and Rename the other. Locate stays on the row, as for dwarves.
10. **The Pets tab wears the colony's own pet's picture** (the first one's), and the tabby's while there is
    none.
11. **Opening Pets selects the first pet,** and changing section or closing the window lets it go, as Colony
    dwarves does with dwarves. Following a pet ends with it.
12. **A pet the slice hides stays listed** with "On another slice" under what it is doing, and can be neither
    selected nor located until the slice shows it, as a dwarf.
13. **At the smallest size (below 650 px tall) the tab row is paid for** with slimmer tabs, 4 px between the
    rows instead of 10, and no DETAILS heading on the card. At 960×540 the window had 3 px to spare above the
    dock before the tabs. The sizes the owner plays at are unchanged apart from the tab row.
14. **The pet's card in the world is unchanged:** clicking the cat still opens its compact card beside the
    dock, with Follow, Locate and Rename.
15. **How to play** says where the list is, on the "Your dwarves" row: "Its Pets tab lists the cat."

## Checked

- `PetRosterTest` (new): the tabs and the planned one, the empty section, the row and the card, the appetite and
  bond words and tones, Locate, Follow and Rename, a second pet, the slice, world picks from either section,
  Labor, opening on Dwarves, one window size, and the layouts at 960, 1280 and 2560.
- `DwarfRosterTest` passes as it was, apart from its fixture being a function the new test shares.
- The player's path in the real game with real clicks at 1920×1080 (a new world, seed 20261123): Colony, its
  Dwarves entry, the Pets tab, Locate, Follow, Rename and Done, back to Dwarves, Escape.
- Not played. The pictures are of a camp one second after the founding, with the bonds set by hand.
