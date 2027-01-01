# Khalia Raid Frames

## v0.12.7 (2027-01-01)
- The icon in the middle of the frame for a debuff you can remove is 7 pixels (was 14 in 0.12.6, 24 before), with the same thin edge in its type's colour and the soft pulse. The frame's coloured border (1 pixel) is what tells you at a glance who needs a dispel; the small icon shows which debuff it is. On frames lower than 44 pixels it shrinks with the frame, to 6 pixels at the least.
- A profile still at 24 or 14 takes the new size. Any other size you set stays. The setting: Auras > Dispel highlight > Middle icon size (now from 6 pixels).

## v0.12.6 (2027-01-01)
- The debuff you can remove shows as a small icon in the middle of the frame: 14 pixels (was 24), with a 1 pixel edge in its type's colour (was 2) and a fainter, tighter pulse. It sits a little above the health text, so the name and the health stay readable. The frame's dispel border is 1 pixel (was 2).
- Debuffs you can't remove (your class can't dispel that type) go in the debuff row at the bottom right of the frame, growing to the left (was bottom left, over the name). Priests remove Magic and Disease, paladins Magic, Poison and Disease, druids Curse and Poison, shamans Poison and Disease, mages Curse; other classes see every debuff in the row.
- Your own buffs and HoTs moved to the top left (was top right), so they don't meet the debuffs on the right.
- Smaller icons, in pixels: debuffs 12 (was 16), buffs 11 (was 14), raid buffs beside the frame 12 (was 18), boss debuff 16 (was 20), big defensives 12 (was 16), role and leader icons 10 (was 12), raid markers 12 (was 14), the missing-buff mark 10 (was 12), Prayer of Mending 14 (was 20). Ready check, rez and summon icons in the middle are 40 % of the frame's height (was 60 %).
- Icons follow the frame's height: the sizes above are for a frame 44 pixels high or more, lower frames get smaller icons (about three quarters on 34 pixel raid frames). They never grow past the size set.
- A size, position or nudge you set yourself stays as it is. A debuff or buff row you nudged left or right keeps its old side. Sizes are on the Auras page and under Appearance > Icons.
- Preview frames show it the same way: a debuff you can remove in the middle, one you can't in the debuff row, and the raid buffs beside the frame.
- This release also brings 0.12.1 to 0.12.5, which were not released on their own: "Rezzing" and "Rez pending" on dead players, the "Now" settings page, and the Renew, Rejuvenation, Regrowth and Weakened Soul timer bars (see below).

## v0.12.5 (2026-12-30)
- Rejuvenation (pink) and Regrowth (teal) timer bars, like the Renew bar: full when the spell goes on, running down to empty, in combat too. All ranks, and the Forever versions. Regrowth's bar follows its heal-over-time part.
- Your own HoTs run along the top of the frame, other players' along the bottom. Top, from the edge down: your Renew (priests) or your Rejuvenation and Regrowth (druids), then Weakened Soul. Bottom, from the edge up: Renew, Rejuvenation and Regrowth cast by other players. A spell has the same colour in both places, and your own HoT never shows twice.
- Each bar keeps its row while its spell is not up. A spell switched off gives its row up and the bars close up.
- Aura icons placed at the bottom of the frame (bottom left, bottom, bottom right; the debuffs by default) now sit just above the bottom bars. The names and the health text stay where they were and are drawn over the bars.
- On small frames the bars get thinner, so all of them together cover at most 60 % of the frame's height (2 pixels each on a 20 pixel high frame).
- Settings under Auras > Timer bars: Renew, Rejuvenation, Regrowth and Weakened Soul on or off, and "Other players' HoTs (bottom)". All on by default. "Whose Renew" is gone; a profile set to "Anyone's" has the bottom bars on. Preview frames show the bottom bars.

## v0.12.4 (2026-12-29)
- Aura icons and squares placed at the top of the frame (top left, top, top right) now sit just below the Renew and Weakened Soul bars instead of covering them. They move up again when a bar is switched off. Icons placed elsewhere stay where they were.

## v0.12.3 (2026-12-29)
- Timer bars swapped: Renew in green at the very top, Weakened Soul in lavender right under it.
- The bars are 1 pixel thinner: 4 pixels on a 44 pixel high frame (3 on 40-player raid frames). A thickness you set yourself is kept.

## v0.12.2 (2026-12-29)
- Timer bars along the top of each frame: Weakened Soul in lavender at the very top, Renew in green right under it. Each bar is full when the spell goes on and runs down to empty as its time passes, in combat too. A recast Renew fills its bar again; the bar goes when the spell ends.
- The Weakened Soul bar shows anyone's Weakened Soul, since it stops your Power Word: Shield whoever cast it. The Renew bar shows your own Renew; set it to anyone's under Auras > Timer bars.
- The bars sit over the top of the health bar and don't change the frame's size. They are 5 pixels thick on a 44 pixel high frame and scale with the frame's height (4 pixels on 40-player raid frames). Thickness under Auras > Timer bars.
- The game draws and runs the bars itself, like the aura icons, so nothing of Khalia's runs while they count down.
- On WoW Forever addons can't pick a debuff on a friendly player by its spell ID in combat, so the Weakened Soul bar takes a debuff with no dispel type, cast by a player, lasting 15 seconds or less. In a group that is Weakened Soul; in PvP an enemy player's short debuff can show there too.
- Settings: Auras > Timer bars, both on by default. Preview frames show both bars.

## v0.12.1 (2026-12-29)
- A dead player being resurrected shows "Rezzing" in green and the rez icon on their frame while the spell is cast. Once the rez has landed it shows "Rez pending" until they accept it (or the offer runs out after 60 seconds). Before, the frames only asked the game, which on Forever never says so for other players' rezzes, so nothing showed.
- Your Khalia tells the other Khalia users in the group exactly who you are rezzing (also through click-casting, a mouseover or a corpse), with a short addon message sent only for rez casts. From players without Khalia the frames take the player the caster has targeted. Resurrection, Redemption, Ancestral Spirit, Rebirth and Jumper Cables, in any client language.
- The mark goes when the cast stops, fails or is interrupted, when the player comes back to life, or a moment after the cast should have ended.
- Setting: Appearance > Icons > "Resurrection being cast (Rezzing)", on by default. Preview frames show one player being rezzed.
- Lighter in a raid: what another player's spell costs is asked from the game once, not at every one of their casts (your own casts are still asked every time).
- New first page, "Now", in the settings and on Khalia's page in /edb: the layout in use, your group and profile, and the three layouts drawn small with the frame sizes and arrangement they have now.
- Khalia's page in /edb says the layout in use under its name ("Party of 5: Party, 116 x 48, players in columns"), has every page as a tab (Hover-casting and Profiles were missing) and a "Preview frames" button at the top.
- Aura filters: the page starts with the box to add a spell; "Pick from my target" sits right under it. What Always show and Never show do is in the buttons' tooltips, and the note about debuffs is under the lists.
- Settings read "colour", as on the site. The search finds them by "color" too.
- Settings window: the picture is behind the header of the first page, as in the other EverlookDB windows, so General starts with its settings. Names as in the other addons: "Unlock to move" / "Lock" (was "Unlock frames" / "Lock frames"), and "Reset this page" on Aura filters.
- Lighter in a raid. A health change now reads each thing about the player once instead of up to four times, the 5-second strip only moves its line between checks, and the tank guess no longer makes new lists every time a buff changes. Nothing looks or works differently.

## v0.12.0 (2026-12-15)
- Lattice has a new name: **Khalia Raid Frames**. Same addon, same frames, and your settings, profiles and click-casting come along when you update.
- `/khalia` (or `/krf`) opens the settings. `/lattice` and `/lat` keep working for old macros, unless another addon of yours uses those words.
- After updating you'll see two entries in your addon list for a moment: the small "settings from Lattice" one carries your settings over the first time you log in, then turns itself off.
- Your own Life Tap sound now goes in `Interface\Khalia`; a file already in `Interface\Lattice` still plays.

## v0.11.11 (2026-12-12)
- Frames sit almost edge to edge by default: 1 pixel between players and between groups (was 2 and 8). Change it on the Layout page.
- Mana bars are hidden for players whose role is set to damage, such as a shadow priest marked DPS. Players with no role set still show theirs. To change it, Appearance > Power bar > Mana: the new "Everyone but damage dealers" is the default.
## v0.11.10 (2026-12-12)
- Fixed the file path shown by `/lattice lifetap`.

## v0.11.9 (2026-12-12)
- `/lattice lifetap` says which sound it played, and whether your own sound file was found.

## v0.11.8 (2026-12-12)
- Fixed: the Life Tap groan didn't play for other warlocks in your group, only your own Life Tap.

## v0.11.7 (2026-12-12)
- The Life Tap groan now hears every version of Life Tap, and `/lattice lifetap` turns it on or off.

## v0.11.6 (2026-12-12)
- New, under General > Fun: a pained groan whenever a warlock in your group casts Life Tap. Off until you turn it on, and you can use your own sound file.
- Mages, warlocks and hunters no longer get a mana bar on their frames, so healers' and tanks' bars stand out. Turn any of them back on under Appearance > Power bar.

## v0.11.5 (2026-12-12)
- Thorns now shows in the buff row beside each frame, next to Mark of the Wild.

## v0.11.4 (2026-12-08)
- The settings window no longer jumps when you drag or resize it: it follows your mouse and stays where you put it.

## v0.11.3 (2026-12-08)
- The small box you get while frames are unlocked or the preview is up now looks the same as in the other EverlookDB addons.
- A name or spell you started typing in a box clears with Escape.

## v0.11.2 (2026-12-08)
- Unlock frames: a small box on screen now has a Lock frames button, and Escape locks too. No more typing /lattice lock or finding the settings window again.
- The same box shows while the preview (made-up frames) is up, with Stop preview; Escape stops it as well. Moving the 5Sr bar gets it too.
- Closing the settings window while the frames are unlocked no longer takes the preview frames away from under the boxes.
- Hover-casting: cancelling the key box with Escape keeps the key you had picked on the button, and the box stops waiting for a key when a fight starts.
- Removing a click-cast binding or a hover-cast key now asks first (click again).

## v0.11.1 (2026-12-08)
- The General page has a picture at the top: a band of adventurers lit by the healer’s staff.

## v0.11.0 (2026-12-08)
- The settings window has a new look, the same as the other EverlookDB addons: a title bar to drag it by, an icon for each page, settings grouped in cards and the search at the top. It is narrower too.
- Switch profiles at the bottom of any page, and Undo (or Ctrl+Z) takes back your last change.
- Your bindings, hover-cast keys and aura filters show as tidy lists with their spell icons.

## v0.10.9 (2026-12-08)
- Frames and their text are a little bigger by default (about 5%).
- A thin mana bar you had from before (3 or less) now gets the new, thicker height. Change it under Appearance, Power bar height.

## v0.10.8 (2026-12-08)
- Names are small and tucked into the bottom-left corner by default, first 4 letters, so the middle of the frame stays clear for health and debuffs. Change it under Appearance, Name.

## v0.10.7 (2026-12-08)
- The mana bar is twice as thick by default, so a healer's mana is easy to see at a glance. Set your own height under Appearance, Power bar height.

## v0.10.6 (2026-12-06)
- Priests: Prayer of Mending now has its own bigger icon in the top-right corner of the frame, with the charges left on it (and no longer also in the small buff row). Move, resize or remove it under Auras, Spell indicators.

## v0.10.5 (2026-12-06)
- A debuff you can dispel no longer shows twice on a frame: the big icon in the middle shows it, the small debuff row in the corner leaves it out. Debuffs you can't dispel still show in the row.

## v0.10.4 (2026-12-04)
- Raid frames: tanks now sit at the top of their group, also the tank Lattice guessed when nobody set roles. Pick another order under "Order inside each group" on the Layout page.

## v0.10.3 (2026-12-02)
- Unlock frames in a raid now gives you the raid frames' box to drag. It used to show the party box when the preview was last set to a party.

## v0.10.2 (2026-11-27)
- Whichever window you click now comes to the front.

## v0.10.1 (2026-11-26)
- The 5Sr bar shows "5Sr" once while you move it, not twice.
- Unlock frames: the boxes no longer sit on top of each other. Party and raid frames share a spot, so only the box of the one in use shows (pick a raid size in the preview to move the raid frames). If you never moved them, the party and raid frames now sit a little lower, under the Tanks box.
- Hover-casting: each key shows its spell on one line and who it lands on under it, and long keys wrap, so nothing is cut off.
- Settings search: the sidebar lights the page of the top result while you search.

## v0.10.0 (2026-11-22)
- New: the 5Sr bar, a thin bar you can place anywhere. After you spend mana it counts up over the 5 seconds; then it turns bright and shows your mp5 while your mana comes back. It shows in combat and fades out after (turn off "Only in combat" to keep it up). Width, height, colours and the mp5 text on the Appearance page. Move it with Unlock frames or `/lattice 5sr move`; `/lattice 5sr widget off` turns it off.

## v0.9.0 (2026-11-22)
- New: the 5-second rule. After you spend mana, a thin line over your mana bar drains for 5 seconds (no Spirit regen), then glows green while your mana comes back. Shown for you and your group's healers; pick who, colours and a seconds number on the Appearance page, or type `/lattice 5sr`.
- Fix: after the latest WoW Forever client update, your character's settings (profile, click-casting) could be saved under the wrong name. They now stay with your character.

## v0.8.0 (2026-11-21)
- Names and health text stay readable on top of the big dispel icon (it used to cover them).
- The leader crown sits beside the role icon instead of on top of it.
- "AFK" and the health text no longer print over each other; the health text comes back as soon as the player is back.
- Smoother in big raids: frames refresh once when lots of players join or leave, and use less memory.
- The preview no longer shows auras or a dispel highlight on an offline player.
- Settings search also finds sections: type export, import, preset, indicator, filter, profile or reset position.
- Aura filters: one highlighted button (Always show); Add from text is a plain button. The dispel highlight's "How" is now "Frame color style".
- Fix: if one change waiting for combat to end failed, the changes queued after it were skipped until the next fight.
- An old "Lattice" folder that is turned off at login no longer reacts to game events for the rest of the session.
- Hover-casting: new keys now cast on you when nobody fitting is under the mouse and you have no fitting target (friendly spells only). A new switch on the Hover-casting page, "New keys cast on me when nobody else fits", sets where a new key's "cast on me" starts. If you used Lattice before, it stays off for you, and the keys you already have don't change.
- AI help works now: the AI help button (or `/lattice ai`) gives you a description of every setting to paste into an AI chat assistant; paste its answer into `/lattice apply`, which shows every change before making it. Changes made in combat wait until the fight is over.
- Settings can be changed from chat too: `/lattice layouts.raid.width 90`; `/lattice get` lists them all.

## v0.7.2 (2026-11-20)
- Settings window: switches, buttons and sliders use a softer shade of the accent colour, an on switch has a dark knob so it stands out, and boxes have cleaner rounded edges.

## v0.7.1 (2026-11-18)

- Settings: an AI help button copies a description of every setting for an AI assistant, and `/lattice apply` runs the commands it gives back.

## v0.7.0 (2026-11-18)

- Chat commands now follow one pattern across all EverlookDB addons: `/lattice help` (or `?`) lists them in the same format as the others; `/lattice search <words>` opens the settings with the search box filled; `/lattice status` starts with the version; `/lattice version`; an unknown command suggests the nearest one instead of printing the whole list. Every old command (and `/lat`) still works.
- The settings window has a search box at the top: type to find any setting.

## v0.6.0 (2026-11-17)

- Hover-casting: each key now lets you choose who the spell is for (a friend, an enemy, or either), whether it falls back to your target, and whether it then falls back to you. Enemy keys list your damage spells. Existing keys keep working as before (friend, then target, never you).
- Hover-casting: the enemy spell list shows your harmful spells only (not mounts, tracking or professions); changing who a key is for clears a spell that can't be cast on that side; the "cast on me" switch greys out for enemy keys.

- Hide long buffs now hides only buffs over 10 minutes, so Thorns and Inner Fire show again (hour-long buffs like Fortitude still hide).
- Hide Blizzard's frames keeps the raid manager (ready check, role check, world markers).

- Fear Ward is on Always show by default, so a priest sees it on the tank. It lasts 10 minutes, and "Hide long buffs" (over 5 minutes) kept it out of the buff row.
- Fix: a preview left on hid your real frames, even in combat. The preview now stops when combat starts and says so in chat.
- `/lattice unlock` and `/lattice lock` do what they say (before, both just switched), and say so in chat. Frames lock when combat starts, also while you are holding a box; the settings window's Unlock and Preview buttons always show the current state.
- Taking click-casting from a shared string keeps only bindings Lattice can use, and hover-cast keys from it work at once, without a /reload.
- Clearer messages: "No spell found" gives an example name and ID, a blank profile name says so, and typing a spell that isn't found under Click-casting or Hover-casting now says so. Replacing the aura filters from text asks for a second click, and importing them says in chat how many were added.

- Settings: text boxes (macro, import/export) get the same draggable scroll bar, and the mouse wheel over them scrolls the page unless you are typing in them. Scrolling stops on whole pixels so text stays sharp, and an open dropdown list closes when the page scrolls.
- The player tooltip now shows in combat too, like Blizzard's frames. To keep it out of fights, turn off Tooltip in combat too (General page).
- Fix: buffs like Renew could vanish when moved to the top-left corner. They grew out of the frame and sat under the raid buff row. Buff and debuff icons now grow into the frame from whichever corner they are in ("Into the frame", the new default under Grow towards).
- `/lattice feedback` and a Feedback button in the settings window show a link for reporting bugs and ideas.
- Fix: closing the character window (for example at a vendor) could show an error about a "secret number" blamed on Lattice. Lattice no longer touches Blizzard's pop-up dialogs, its Escape-to-close list or its Edit Mode frames. Escape still closes Lattice's settings window.

## v0.5.1 (2026-11-16)

- Debuffs you can dispel are easy to spot: a big icon of the debuff in the middle of the frame, edged in its type's colour (blue Magic, purple Curse, green Poison, brown Disease), with a soft pulse around it. Works in combat. Size, pulse and on/off under Dispel highlight (Auras page).
- Raid buffs show only the ones you can cast by default: a priest sees Fortitude, Divine Spirit and Shadow Protection, a mage Arcane Intellect. Classes without a raid buff see all of them. Change it under Which buffs (Auras page): only mine, all, or pick them one by one. Want another buff in the row, like Thorns? Add it by name. To keep one out, put it on Never show (Aura filters page).
- Sharing a setup: Export my setup gives one string with everything (layout, positions, sizes, colours, auras, indicators, filters). Paste a friend's string and click Import and use: it becomes a new profile and is used straight away; your old profile stays in the list. Tick Include my click-casting to share that too; only players of the same class can take it.
- Low health warning: the empty part of a player's health bar turns red when they drop below 30% health, so players in danger stand out. Off by default; turn it on under Appearance.
- Seconds left on buff and debuff icons: turn on "Seconds left on buff and debuff icons" on the Auras page to see the time count down as numbers. Off by default.
- Settings window: settings that depend on another one grey out as soon as you turn that one off, and come back when you turn it on. Many labels and help texts are clearer. The large raid layout settings moved from General to Layout. Missing buff mark has its own heading on the Auras page.
- Resetting a profile, deleting a profile, removing an indicator, resetting the aura filters and resetting positions ask for a second click first. To delete a profile, pick it, then click Delete it.
- Turning on "Hide Blizzard's party and raid frames" works straight away, without a /reload.
- The preview shows the big dispel icon and the low health warning.
- Fix: clicking "Add my class's HoTs and shields" again put the new markers on top of the old ones. They now go in a free spot.
- Fix: the Profiles page didn't show its message after creating, copying, renaming, resetting or importing a profile.
- Click-casting and hover-casting: a spell typed by name or ID shows its name, not a number.

## v0.5.0 (2026-11-16)

- Settings window: a proper scroll bar you can grab and drag, or click above or below it to jump a page. The mouse wheel no longer changes sliders, so scrolling down the page never changes a setting by accident. Type a number in the box beside a slider for exact values.
- Tank frames: in raids, each tank gets a frame in a small block of its own, with what that tank is targeting beside it (red hostile, yellow neutral). Uses assigned roles and Lattice's tank guess, so it works with no roles set. Unlock frames to move it. General page: on/off, targets on/off, also in a party.
- Missing buff mark: priests see a small Fortitude icon with a red edge on everyone who doesn't have it; mages the same for Arcane Intellect (mana users only), druids for Mark of the Wild. Works in parties and raids. Other players' auras can only be read out of combat, so it is worked out then and kept during a fight. Auras page.
- Range by your heal: priests, druids, shamans and paladins fade players by the range of a heal they know (40 yards), instead of the game's rougher check. General page.
- Class presets are Classic spells only. Priests get a Weakened Soul marker (who can't take a shield yet) next to Renew, Power Word: Shield and Fear Ward; paladins get Forbearance. Already added your presets? Click "Add my class's HoTs and shields" again to add the new ones.
- Raid with one column per group: order the players inside each group by class (or by role). Layout page.
- Raid buffs get their own row beside each frame: Fortitude, Mark of the Wild, Arcane Intellect, the Blessings and the like, from anyone, so you can see at a glance who is missing yours. It sits left of the frame and grows to the left; you can move it to the right side. The buffs are in the same order on every frame. A clock sweep on each icon shows the time left, and hovering it shows the buff's tooltip. It shows in a party and solo; in a raid only if you turn on "Also in raids" (Auras page). The buff icons on the frame keep your HoTs and shields.

## v0.4.6 (2026-11-15)

- The big defensive icon only shows real defensives (Shield Wall, Last Stand, Evasion, Divine Shield and Protection, Blessing of Protection, Ice Block, Deterrence, Barkskin, Frenzied Regeneration). Before, ordinary buffs like Arcane Intellect or Find Herbs could show there.
- Out-of-range players fade a little more (35% instead of 45%; General page).

## v0.4.5 (2026-11-15)

- Long debuffs nobody can dispel (over 10 minutes, like Boosted Rest from a camp tent) are hidden by default. The game doesn't let addons hide other players' debuffs by spell, so this goes by type and length: magic, curses, poisons and diseases always show. Turn it off under Auras: "Hide long debuffs".

## v0.4.4 (2026-11-15)

- Never shown by default: tracking (Find Herbs, Find Minerals, Find Treasure, Find Fish, Track Beasts and Humanoids, Sense Demons and Undead), Might of Stormwind and Boosted Rest. Change it on the Aura filters page.

## v0.4.3 (2026-11-15)

- Fix: an error at login that could stop the frames from loading.

## v0.4.2 (2026-11-15)

- Buff icons skip long buffs (over 5 minutes, like Fortitude or Mark of the Wild) by default, so your HoTs and shields stand out. Turn it off under Auras: "Hide long buffs". Spells on your always-show list still show.

## v0.4.1 (2026-11-14)

- The party frames can be dragged like raid and pets: grab the box anywhere, even over the frames, and it covers a whole party when you're alone.

## v0.4.0 (2026-11-14)
- **Tank guessing.** With no roles set, Lattice picks the tank from the raid's main tank mark, Defensive Stance, Bear Form and Righteous Fury. In a group of five it picks one player, or the only Warrior. The guessed tank gets the tank icon. Fix a wrong guess with Ctrl+Alt+Right-click or `/lattice tank`, `notank`, `autotank`. Can be turned off on the General page.
- **Power bars by type and role.** Energy is hidden (rogues, druids in Cat Form), rage shows only for tanks (warriors, druids in Bear Form), mana shows for everyone. Druids switch as they shift. Change it per power type on the Appearance page.
- **Aura filters.** A new Aura filters page: always show or never show buffs and debuffs by name or spell ID, with Classic defaults (Power Infusion, Innervate, Blessing of Protection and Soulstone always shown; Clearcasting, Flurry, Enrage and other short procs hidden). Import and export as plain text. Ctrl+Alt+Right-click a frame to pick from that player's auras. The game only lets addons pick out a few debuffs on friendly players by ID, so for most debuffs these filters have no effect; buffs always work.
- **Polish.** Bars no longer sweep when a frame switches to another player. Heal and shield bars are smoothed too. New dispel style "Border and a light tint". Optional: no aggro border on tanks. Dropdowns and sliders grey out when they don't apply.
- **Fixes.** A ready check started within 6 seconds of the last one is no longer wiped. Dead and offline looks are refreshed only when that state changes, not on every health tick.
