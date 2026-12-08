# Changelog
## 4.2.3
### WoW 12.2
- Blizzard now locks its Cooldown Manager icons and bars to addons in combat. thingsUI no longer throws errors there: what it changes on them (layout, Hide Aura Overlay, hidden duplicates, text, borders, glows) waits until combat ends, and procs show Blizzard's own glow meanwhile
- Groups keep greying out spells on cooldown in combat, and the Charge Bar keeps counting charges (exact for spells with up to 2)
- Damage meter bars stay full in combat (12.2 doesn't let addons size a bar from those numbers; the numbers still show), and Kick Tracker shows only the kicks it can name
### Performance
- Groups redo their layout with about a tenth of the work (each tracked cast, totem or cooldown rule in combat), no longer when the raid roster changes, and for timers or totems only when a group shows one
- Timers do nothing on cooldown updates when you have none, and standalone timers no longer re-place their icon on every cooldown change
## 4.2.2
### WoW Forever
- The retail pack no longer offers its updates here (its Aura Bars and Icons belong to retail specs), and importing one leaves retail specs out
### Fixes
- Aura Combo Bars: debuffs on your target update when you change target, instead of staying lit from the last one
- Aura Icons set to Always in a group: target debuffs follow a target change too
- Party and raid frames sit right after swapping to a profile with another frame size
- Groups: aura icons that couldn't take a new size or border in combat get it once combat ends
- Blizzard's proc art (the glow by your character) no longer hides the borders of Cooldown Manager and group icons
## 4.2.1
### WoW Forever
- Spell ranks: anything set on one rank (Aura Icons/Bars, Groups, Aura Collections, Timers, Kick Tracker, Spell Editor) counts every rank
- Forever's own racials, potions, healthstones, interrupts, spell lists and Aura Collections, plus a new Drink collection (every drink buff)
- One spec per class: per-spec settings sit on the class, the role rule uses your group role, Delve is gone from places
- Installer: retail CDM layouts stay out, Character Setup gives NHT. A Quick Setup now counts as a finished install
### New: Aura Combo Bars
- A bar of minibars that color in while their auras are up: one per buff or debuff, or a count minibar that fills one step per aura (Withering Bolt: 3 DoTs up = 3 colored)
- Color When: Any / All / None Is Up, or How Many. Auras from the spec's list, an ID or name, or a linked Aura Collection. An aura can show here and in Aura Icons, Aura Bars or Groups too: the menu says where else it shows, with links
- Bar or Text (a line of words that color in), your own text (or none) and text color per minibar, UPPERCASE, name / duration / stacks text like Groups - Bars (the time in its own size, a Low Color under N seconds), a name that gives way to the time while active, a Static or Duration fill (the shortest aura or one you pick, for the whole bar or per minibar)
- Glow the bar when all are active or when one is missing (in combat only if you want), Glow While Active per minibar
- A bar belongs to its class (Load On picks the specs), or Global with Load On any spec or class. Editing Spec shows and edits any spec's bars
- Standalone with its own mover (Inherit Width from Anchor) or in Bar Setup, Visibility, exports and Profile Sync
- Works on secret auras in combat. All / None and the glow need the aura in Blizzard's Cooldown Manager: the menu names the ones missing and opens Cooldown Settings
### New: Groups - Text
- Auras and cooldowns as lines of text: [name] [cd] [stacks], with anything you like around them
- Auras work like Groups - Bars (Spec/Class/Global, Aura Collections, Blizzard filters, sorting, Visibility). A cooldown line shows while the spell is on cooldown (not the GCD), then hides, stays or shows a Ready Text. An aura line can stay or show a Missing Text while the aura is down
- One group serves every class: a character gets its spec, class and Global lines for spells it knows. Max Lines fills cooldowns first
- Own colors per part (the time can turn a Low Color under N seconds), left/right/center alignment that doesn't wobble, UPPERCASE option
### New: Kick Tracker
- Your group's interrupts as bars (off by default). In keys it reads Blizzard's meter, so a cooldown only starts when that member's interrupt count went up
- Cooldowns from class, spec and talents (inspected before the key). Healers without a kick get no row, warlocks follow their demon
- Colors tab customization: name, bar, background and time each get a color per state (Ready, On Cooldown, Almost Ready) or the class color. Almost Ready is the last few seconds before a kick is back, and can glow too.
- The usual look and anchor options, the time in its own size, Visibility (dungeons to start), exports and Profile Sync. Off means nothing runs; /tui kick shows what it knows
### New: Raid Frame Builder
- Sorts ElvUI's raid frames by your own name list, everyone else by name. Open Builder (/tui rf): drag frames, Sort by Role, Stack Classes, Save
- Layouts are account-wide, Enable is per profile. Export/Import shared with things for EUI
- Changes wait for combat to end, and nobody is ever left out
### Character Setup (/tui alt)
- New window like the things for EUI installer: a row per addon (Install / Reinstall / Update / Load), Profile... and 1440p / 1080p
- ElvUI and BigWigs switch per spec on classes with a healer or Aug spec: FHT there, NHT on the rest
- New: BigWigs (NHT + FHT) and Blizzard CDM layouts per spec from the things for EUI pack, also in the installer
- New: Platynator profile import.
- The login popup lists what it loads and the CDM layouts you're missing (Everything / Everything but CDM / Skip), and no longer blocks keybinds
- Pack updates: you're told at login when the NHT/FHT pack changes. Review shows only what changed, with your own edits unticked (/tui updates)
- Old presets, Multi-Spec role profiles and per-spec Edit Mode switching are gone
### Profile Sync
- New Sync tab: tick profiles to keep in step and pick modules (All, or Some: single groups, Aura Icons per spec, styles, CDM parts). X/Y and W/H stay per profile unless ticked
- Pushes on profile switch, logout or Sync Now; Take It From... pulls first. Groups match by name and ask on differences; Aura Icons/Bars and Aura Collections follow along
- A reset, imported or outside-copied profile leaves the sync. Green S on synced modules, exports carry the setup, installer page
- Copy modules or single items between profiles: Import - Export - Install > Profiles (and ElvUI's Module Copy)
- Damage Meter and Minimap are exported now
### CDM & Spell Editor
- Spell Editor has its own Modules entry, its settings in tabs (Show, Look, Glow, Text, Aura On Top), and lists only this spec's spells (plus ones you dragged between categories)
- Spells the CDM doesn't list (Wrath) sit at the bottom of the list, or type a Spell ID. Show In puts one in Essential or Utility at the position you pick
- When You Can't Cast It per spell: Not Enough Power / Not Usable with Desaturate, Tint and Alpha, wherever the spell shows (CDM icons, the spells above, Groups - Icons, Timers, racials). Out-of-range red still wins
- Show per spell: Visibility rules or Only On Cooldown / Only When Ready take it out of the row (and out of Groups - Icons)
- Aura Icon On Top: an Aura Icon covers a cooldown while its aura is up (Garrote's DoT over Garrote, or any other aura), with optional Spell Cooldown On Top while it covers it
- Per spell: Aura Overlay, swipe direction and color, Recharge Swipe, Pandemic Glow and own glow style. Per buff: glow and Invert Swipe
- New Layout > Aura Overlay: Hide Aura Overlay, aura swipe color and direction, Pandemic Glow (Blizzard / Hidden / Custom)
- Charge spells show the full swipe while a charge recharges (off in Settings or per spell)
- Cooldown Settings stays closed once you close it; an overflowed icon takes its new row's text
### Aura Icons & Aura Bars
- Aura Icons measure like CDM icons (size, zoom, border outside), existing ones keep their look
- Show: While Active, Always (idle greyed) or Only When Missing, in groups too: Always keeps a fixed slot there and the aura draws on it. Only When Missing works in combat through the CDM
- When You Can't Cast It for the spell behind the aura (in a row, or on Always / Only When Missing)
- Aura Type reads Auto, no more empty Icon/Bar 1-3 slots, and an aura you talented out of goes away (rows and Bar Setup close up)
- Frame Level next to Frame Strata, Custom Icon, sample text in the previews
- Pixel Glow's Bordered Stroke works without Show Border: a stroke only while it glows (Groups too)
- Aura Bars, Totem / No Aura Timer: While Missing a Buff (Timer & Ticks tab) changes the bar's color and/or its text, in combat too (a Death and Decay bar that turns red when you step out of it)
- Aura Bars: Fill By Stacks (Groups - Bars too), list split like Aura Icons', Move Up / Down in Bar Setup per spec
- Aura Bars: Show In > Bar Setup works on any bar. Other specs' bar with the same number stays Standalone, and Bar Order says why a bar sits out
- Position in Row is the icon's real place in Essential/Utility (1, 2, 3 = the first three)
- Duration: Color When Low (a color under N seconds, secret auras too) and, on Aura Bars, its own Font Size. Groups - Bars got both
### Groups
- Add Buff lists your spec's Cooldown Manager buffs (on Class: every spec's), then the common ones
- Borders sit inside the icon like WeakAuras and Spacing shows the real gap (your groups look the same). The group's border covers everything in it unless an Aura Icon overrides it
- Stroke on borders, pandemic styles with Preview Pandemic, rebuilt Pixel Glow; Styles carry all of it
- Copy Group, Tab Color, Frame Strata / Level, Show Caster Name (with class color)
### Other
- Charge Bar: Fill Direction (left, right, toward or from the middle); a spell down to one charge shows as a single bar or in the CDM
- Charge Bar: new settings page. One Editing Spec picker, Show In (Bar Setup or Standalone) per spec, and a spec's own layout covers everything: height, ticks, text, anchor, width and offsets
- Bar Setup: Height by Position, and a red ! when a spec sits in two setups
- Bar Setup: an Attached class bar picks its Position: Top (ElvUI), Bottom of Health, Above or Below the player frame, with X / Y
- Cluster Positioning: FocusTarget frame, right of Focus with a 1px gap
- ElvUI Filters: Copy Auras From on Aura Indicator filters (Class, Profile, Global, Pet or any class) adds the auras it lacks, nothing gets overwritten
- Mini Meter: your own row works in combat (tooltip, spell list, popout), Reset on New Instance asks, Reset When M+ Starts, swap options, nicknames stay in combat
- Visibility: Only As Tank / Healer / DPS everywhere, Timers got Visibility
- Anchor To lists your Groups (Icons, Bars, Text) and Aura Combo Bars, and two frames anchored to each other fall back to the screen instead of throwing an error
- Timers: Starts When > Its Aura Appears, for passive procs with a lockout (cheat deaths like Purgatory): the timer starts when the Cooldown Manager shows the aura and runs the time you set. Desaturate While Running
- Standalone Timers: Frame Strata / Level, Anchor Point and offsets for the duration text. Buff Bars: Background Color
- Spell pickers show tooltips, ElvUI Party Frames in Anchor To, Account Settings > ElvUI Private imports everything
- New commands: /tui icons, /tui aura <spellID> [watch], /tui prof all, /tui prof spec, /tui prof fight (the slow frames of a boss fight and which addons spent them)
### Performance
- Raids and spec swaps: far fewer rebuilds of Buff Bars, Bar Setup, Groups, CDM text and the player frame; group members' spec changes are ignored
- Stealth and form changes: hidden CDM icons no longer flash back, and the bar stack only rebuilds when the width changes
- Glows only animate while their aura shows, unused aura groups switch fully off
- A tracked cast only updates what uses it; Visibility and Aura Collections only work when asked
- Profile switches rebuild the options later, item cooldowns in groups update at most 10 times a second
### Fixes
- Auras: Auto debuffs no longer jump in groups, and the right CDM entry is tracked (Lifebloom after 12.1.5)
- Auras picked from the Cooldown Manager list find their buff when it has another ID (Nightfall), in Aura Icons, Aura Bars and Groups, and no longer pull in another spell's buff the CDM wrongly lists with them (Spirit Walk showed Spirit Wolf, Blizzard's own bar does too)
- A buff with several forms counts all of them: any Demonic Art shows Overlord, Mother of Chaos and Pit Lord
- Auras the game only shows on the personal nameplate (Crusading Strikes) now show in Aura Icons, Aura Bars and Groups
- Aura Icons and Bars with Totem / No Aura Timer hide Blizzard's buff copy too (Summon Darkglare showed twice)
- Groups - Icons: auras make room for a totem icon that shows up in combat instead of sitting on top of it, and the totem icon follows the group's aura swipe (inverse, off)
- Bar Setup: Hide Power Text also hides ElvUI Custom Texts attached to the power bar (the pack's power %)
- Previews: the sample cooldown number replaces a running one instead of sitting on top of it (totem icons in Groups)
- Pixel Glow on Aura Icons and Timers starts with short lines again (it covered the whole icon like a border)
- Stack and charge numbers stay above glows, dragging a mover keeps its anchor
- Buff Bars: stacks set to Icon sit on the icon again (after Bar they stayed in the middle of the bar), and a stack font change in Bar mode keeps them where you put them
- Charge Bar: anchoring to the ElvUI Class Bar, the Top of the Bar Setup Stack or after the last Buff Icon works (it fell back to the screen), its mover moves it, and the position settings no longer hide while it sits in Bar Setup
- Aura Bars: Ticks work in combat. Aura Icons keep their 1px edge when active
- Trinkets and items no longer grey out on the GCD or vanish after a loading screen
- A druid's hidden classbar keeps the CDM width; ElvUI raid frames start a new column in the right spot
- New Groups - Bars groups start at screen center; MinimapButtonButton mouseover is instant
- Timers: Auto Duration no longer takes the cast time for a duration
- Mini Meter: per-second values under 1 no longer show every decimal

## 4.2.0
- Special Icons and Special Bars renamed to **Aura Icons** and **Aura Bars**, makes more sense or something maybe idno.
### CDM
- New: Aura Icons can sit inside the Essential or Utility row, like EUI's buffs in Essentials. Pick "Show In" → Essential/Utility Cooldowns and set "Position in Row", or use Add Aura Icon in CDM → Layout → Essential/Utility. They use the row's duration and stack text unless you tick Override CDM Row Text
- New: no more doubles in CDM. Spells, trinkets and racials you put in a Group, the spell your Charge Bar tracks, and auras you show as Aura Icons/Bars or group auras, are hidden from Blizzard's rows (toggle in CDM → Settings)
- New: CDM → Spell Editor, glow (on proc / always / never, own color), cooldown text and stacks/charges (hide, size, color, position) for one spell at a time. Aura Icons you put in a row show up in its list too, with a button to their settings. Two tabs: Cooldowns (Essential/Utility) and Buff Icons (duration text and stacks per buff, kept apart from the cooldown of the same spell). Buffs an Aura Icon or Aura Bar already shows are pink there, with a button to their settings. X/Y offsets work without picking a point too
- CDM options split up: Layout (Essential, Utility, Buff Icons, Glow), Spell Editor, Racials, Trinkets, Cluster Positioning, Settings
- New: on-use trinkets can go straight into Essential or Utility (CDM → Trinkets → Destination), no need to drag them in Blizzard's Cooldown Settings. Blizzard's own copy hides itself
- Trinkets: Hide Cooldown now hides the trinket everywhere, also from its Destination row or group
- Fixed CDM stack and charge text drawing bigger than the same font size elsewhere: ElvUI's skin made it skip the icon's (and the UI's) scale. It follows its icon again like the cooldown text, so those texts get smaller and you may want to raise their size
- The options preview (thingsUI CDM/Groups/Aura pages or Cooldown Settings open) shows sample cooldown and stack/charge text on CDM icons in their real style, Spell Editor tweaks included, and spells with an Always glow or an own glow color glow in it
- Racials put in a Group no longer show in CDM as well
- Auto-enable Cooldown Manager now turns the Cooldown Manager back on whenever it is off (it only did this once per character). With it unticked, thingsUI says in chat once why the CDM rows are empty
- CDM rows keep their thingsUI layout in Edit Mode instead of falling apart (while "Lock CDM viewers in /editmode" is on, the default)
- Cluster Positioning: unit frames keep the same gap whether Essential or Utility is the wider row (they moved closer going from 5 to 6 essentials)
### Aura Collections
- New module: Aura Collections, named aura lists for Groups - Icons and Groups - Bars. Edit a collection once and every group using it follows
- A collection is a spell list or Blizzard filters (Big Defensives, External Defensives, Important, HoTs and Shields, Crowd Control; tick several to show auras matching any of them), and can pull in the spells of an ElvUI filter. A Blizzard filter needs no list: the game decides what counts
- New built-in: Defensives (Blizzard's BIG_DEFENSIVE filter). The old Ready-Made Sets are collections now, and sets you already added follow them. Every collection can be renamed, built-ins too (clear the name to get the original back)
- Blizzard's Buff Icons copy of an aura a filter group shows hides too (with the duplicates toggle)
- Opening Blizzard's Cooldown Settings also previews Groups and Aura Icons/Bars, like their options pages do. Their options pages open Cooldown Settings too (and close it again if they opened it), like CDM and Buff Bars already did
### Visibility
- New Visibility tab on Aura Icons, Aura Bars and Groups - Bars, and a much bigger one on Groups - Icons: Show (Always / In Combat / Out of Combat / Never), Solo / Party / Raid, Only In (Open World, Dungeon, Raid, Delve, Scenario, Arena, Battleground, Housing), Only in Form (your class's forms, like Cat / Bear / Moonkin, or No Form) and Hide When (Mounted, No Target, No Enemy Target, Resting). Every rule you set has to match; ticked boxes in one list are alternatives
- Aura Icons and Bars inside a group follow the group's rules; the options pages keep showing everything as a preview
### Aura Icons & Bars
- New: Aura Type on Aura Icons, Buff or Debuff (both, as before) / Buff (on you) / Debuff (on target). Fixes an icon like Fiery Brand showing twice in a group: it is a debuff on the target and an aura on you
- Groups: Add Aura Icon / Add Aura Bar is one list now. A spell that already has an icon or bar moves into the group, any other spell gets a new one. The list says where each one sits today (group, Essential/Utility, standalone)
- Aura Icons: the side list has its own Essential Cooldowns / Utility Cooldowns headings
- Aura Bars: Copy Bar, like Copy Icon on Aura Icons
- Reverse Fill for Aura Bars, Groups - Bars and Buff Bars (totem ticks follow it)
- Fixed Edit Bar in Groups - Bars, and right-clicking an Aura Bar/Icon mover, opening the module page instead of that bar or icon
- Groups - Icons with a sorted Aura Order can pick one Style for all their auras (Order tab). Sorting puts every aura in one shared list, so per-entry styles can't apply there; their style selects grey out instead of silently doing nothing
- Aura Bars and Groups - Bars: color for name, duration and stacks text
- Groups - Bars: stacks got their own outline, like Aura Bars
### Groups
- Fixed Concentrated Silvermoon Health Potion and silver Alluring Nostrum getting the Fleeting border (they have no Fleeting version)
- Potion of Zealotry (and its Fleeting versions) is a known potion now: ranks group together and Common Items lists it
### Movers & frames
- Picking a new Anchor Frame anywhere (Aura Bars/Icons, Groups, Buff Bars, CDM rows, Charge Bar, Timers, Bar Setup, focus frame) resets the points to CENTER/CENTER and the offsets to 0, instead of keeping numbers meant for the old frame
- Fixed nudging thingsUI movers (mouse wheel / nudge window): Essentials jumped, locked movers could be nudged, and Aura Bars/Icons, Groups and Timers saved a weird anchor
- Fixed a new Groups - Icons group (or a standalone Timer) snapping back to the middle in /emove until a reload, after switching profiles: its mover still belonged to the other profile's group with the same number. Mover names follow group renames too
- New: Group Frame Anchor (ElvUI QoL), keeps party/raid frames on one corner of their mover so they grow away from it, also near the screen edge
- New: Action Bar 2 and 13 (ElvUI QoL). Bar 13 is the bar Blizzard and EllesmereUI call Action Bar 6, so coming from EUI your spells sit there. Preview both, copy one onto the other (the source stays), move keybinds over. Optional: keybinds follow the bar your profile shows, and the shown bar fills itself on each spec when it's empty
### Installer
- Turns on Chat → Voice Chat → Hide Voice Buttons
- Quick setups and Alt Profiles also set your healer/dps spec profiles (FHT/NHT) from the role presets
### Commands
- Everything lives under /tui now: `/tui` opens the options, `/tui install` the installer, `/tui alt` the alt profile setup, `/tui prof` the profiler.
### Performance
- Performance: Hide Aura Overlay runs one full pass per cooldown update instead of three (plus the nested ones it triggered on itself)
- Performance: Buff Bars only re-lay bars that actually changed, and stop re-setting strata and anchor on every aura update
- Performance: CDM layout passes no longer re-anchor proxies that are already in place (that woke cluster positioning every time)
- CDM modules share one Blizzard hook per viewer instead of five separate ones on Essential
- CDM text follows ElvUI's Cooldown Manager text options again on newer ElvUI versions
- New /tui prof: thingsUI load time, plus thingsUI, ElvUI and ElvUI_Libraries CPU from Blizzard's addon profiler
### Class Stuff
- DH: Charged Bars spell swap (Veng: IS -> Fracture, Havoc: IA -> Fel Rush)
- Plenty of buffs and stuff moved around
- Not halfway done with class presets, soontm.

## 4.1.8
- Fixed special icons breaking when secret auras (Lifebloom++) blocked styling
- Fixed grouped special icons staying hidden after visiting options
- Fixed Essential->Utility overflow icon vanishing after loading screens
- Installer: Everything!/quick setup errors no longer strand you on page 1
- Full Install now includes ElvUI Global + Private settings
- Quick setups import the Alt Profile preset and set it default
- New standalone Private / Global / Alt Presets import buttons
- Updated bundled ElvUI private/global and alt preset strings
- Removed Buddies presets

## 4.1.7
- Performance: Kinda substantial buff, reined in some combat and bag update stuff that were off the chainhooks
- Alt setup should load profiles automatically now, and only show one popup for platynator and private profile

## 4.1.6
- Fixed player power bar detached on FHT import
- Export moved to it's own tab
- Config layout stuff
- Totem icons should show style glow and timer preview
- Timers can also use styles
- NHT plugin update: Added more classes to groups
- Alt Setup: the preset popup now warns about deleted/renamed preset profiles and notes when Platynator nameplates are in use; popups are movable, centered and outlined
- Installer: Everything! as a quick setup - imports.. everything?
- New ElvUI profiles created from scratch offer to copy from your preset profile (or opt out)
- Special Bars: new "Show In" dropdown, Bar Setup, Standalone, Groups
- Add Special Bar/Icon and "New Special Bar/Icon (from spell)" now work when editing another spec
- Special Icons/Bars: the "Copy from..." popup got a class dropdown, no longer clips its bottom row

## 4.1.5
- Skinned mini meter: 
- - always show player
- - don't sometime stop when player die
- - custom color bars when not class colored
- - tooltips
- - class colored names option
- Added "Hide Pandemic Glow" toggle in CDM tab.
- Moved CDM toggles to its own tab.

## 4.1.4
- NB: Reworked pixels alignment and some sizing, so some things like icon groups size will be off and position to their anchor may be 1-2px off without an update\adjustment.
- Fixed export string
- Bar heights should no longer bleed from Global into other bar setups
- Alt profile presets can now be set on role so you only need one. A popup reminder show up when a characters profile differs from the preset.
- Added quick setup and elvui private & global to setup.
- Picking Details! now imports the profile as well, if missing.
- Racials respect CDM placement when assigned to be there
- Timers show in group preview/test mode if in a group
- Styled buffs now get the style's border and bordered stroke
- Fixed Match CDM Anchor Icons being weird with bordered stroke


## 4.1.3
- New profile presets with new positions

## 4.1.2
- Tweaked spec change refresh
- Glow shows in group previews
- Test mode preview didn't turn itself off when going directly to another elv menu
- Moved border stroke to glow options -> bordered stroke. Takes over the border size (thickness)
- Pixel glow clean fix #83 and a half
- Switched all icons over to ElvUI's CDM skin to get rid of some weird stuff I did. Will need to turn on borders for icon groups if their not, and change spacings from f.ex 1 to -1, and offset that were 1-2 px extra cause of my shitty border thing, can go back to normal offsets. (or just reimport plugin presets). 1 pixel should be 1 pixel, as long as the correct UI scale is used.
- Added delete button to groups, remove spec icons\bars from custom group is now a yellow minus, red X perma delete
- Special Bars shouldn't be able to choose a custom group when in a bar setup anymore
- Timers now reacts if the spell is part of an totem event
- Added totem timer toggle to specials

## 4.1.1
- Forgot to update alt preset export for ElvUI's new data format, woops.
- Edit Mode layouts can be assigned to other specs in /tuialt, auto-switches on spec change.
- LibCustomGlow for Essential\Utility viewers (CDM -> Glow)
- AuraContainer glow for group icons when sorted
- Fixed trinket blacklisting fucking things up, showing wrong cooldown\not showing CD at all
- Fixed error when removing a special icon
- Added a temu Pixel Glow that works on aura containers
- Fixed sliders only moving one step per drag in most panels
- Buff Icon count fighting with Elvs skinning
- Fixed inherited-width bar groups sometimes getting the wrong width after spec change

## 4.1.0
- Fixed max group icons not working
- Small rename for clarification that spells are cd, not buff (request)
- Not show style warning if bar is part of a bar setup
- Fixed bars not previewing correctly
- Style picker for groups, custom group picker
- Option pages build on demand so it doesn't lags out the whole config (mybad)
- New Aura Order / Bar Order in the Order tab for groups - manual or time-sorted (longest/shortest/newest/oldest)
- Sorted order makes Max Icons / Max Bars actually cap live auras
- Max Bars works in manual order too (cuts everything past the first N lines)
- Bar groups: Order tab matches icon groups - Global/Class/Spec blocks reorder with arrows, live order preview
- Bar groups: Layout and Position merged into one tab, Max Icons moved to Order tab
- Special bars in a bar group can be set to Buff/Debuff - target DoTs render again
- Fixed random buff icons in vehicles, mind control and loading screens - untrusted groups hide and shouuuld recover automatically
- Fixed random enemy buffs when tracking buffs with unit target/focus
- Fixed live bars/icons popping up on top of test mode previews
- Fixed newly added buffs landing mid-list after reordering
- Fixed scope-picker popup leaking frames when closed with X
- Share export/import rewritten for ElvUI's new data format (!TUI2!) - old strings and the built-in presets must be re-exported
- Mixed groups: buffs and target debuffs can live in one icon group - debuffs attach to the group's edge (new Debuff Side option: Auto/Top/Bottom/Left/Right)
- Style "Use style on" links moved to the Styles tab
- Popups don't inherit configs transparency if any
- Fixed deleted groups leaving their aura containers running in the background


## 4.1.0-beta3
- Fixed minimum width not doing shit when CDM is empty (when leveling etc)
- Custom Groups can quick add Special Icons, or add\move existing ones.
- Special Icons stack counter had a higher frame strata than the glow, woopsie.
- Class Bar got an whole class option, so it shows when leveling and cleans up the list a bit.
- Hopefully fixed buff bars sometimes inheriting special bars style when shuffling stuff in CDM
- Added a profile setup popup for alts (/tuialt), choose profiles for elv, grid, bw, br and editmode in one window. Still need to set editmode for other specs one time tho cause idontfuckingknowdude.
- Add auras to custom groups with spellID or a dropdown with the importantish ones. Multi add groups in cg -> auras.
- CGs can be anchored to buff icons, so auras can piggyback of them.
- Fixes to mini meter: death log, layout\design.
- Special icons/bars render via aura containers. Grouped special icons live in the group's lane. glow styles: pulse/proc/marching ants, not as nice as libcustomglow but we can't do that with auracontainers atm... pandemic texture for dots was luckily a thing in last build.
- New module Groups - Bars: aura-driven buff/debuff bars w/ spec/class/global lists, presets, special bars fold in, half-width bars share a line, inherit w/h from anchor
- Custom groups renamed Groups - Icons, entry counts in the scope tabs, centered growth (h/v) for icons AND the lane
- Trinkets tab moved as a module to a tab in CDM: hide cooldown and buff separately, blacklist by item, and move to a custom group.
- Add buff = externals only, special picker simplified (no icon/bar split, live = green)
- Test mode covers icons/bars/specials with stand-ins for everything, hopefully.


## 4.1.0-beta2
- Skinned minimal dmg meter thing
- Anchor support and extra layout options for MinimapButtonButton addon

## 4.1.0-beta1
- Racial reworked to fit with blizzard new cdm stuff

## 4.0.4
- Added copy special buttons more places
- Added style presets to specials
- Added text to the Essential mover (when cluster is enabled) pointing out it's the master of the movers. Hope that won't be a movie title.
- Added focus frame to cluster and anchor list.
- Swaped links out for a counter in the dropdowns for custom groups etc, got kind of messy.
- Filter added to copy specials popup. Sort list by style toggle.
- New preset string: added some prot pala and shadow specials, more preset stuff coming, prob before 12.1
- Import wizard popup when importing strings. Choose to nuke and overwrite everything exported, or just the modules and the stuff you want from them. Swap from input to popup for export as well. 
- Removed "Accept" button validation from import field.
- French referees apparently really really like englishmen, especially in quarter-finals.
- Bar Setup default Y-offset was wrong, set the default order to Power -> Class -> Charge -> Cast
- Bar Order height weren't stored per setup, woopsie.
- CG spells in Class didn't check if you actually knew it woopsie x2
- Merged cluster settings.
- Hide spec tab for global bar setup.

## 4.0.3
- Fixed Special Bars flicker caused when casting f.ex Mind Flay Insanity
- Tried integrating ElvUI's CDM skin border into the spacing\gap math (If it doesn't work, Claude did it)
- Fixed levelup refresh (DannyG the legend)
- Auto-enable Cooldown Manager on new characters (toggle in CDM menu)

## 4.0.2

- Disabled mode for Power Bar @ Bar Setup, when you don't need to see mana like for dragons etc
- Fixed Power Bar when in attached mode, causing attached height bleeding into Global height
- Added Disable Aura Overlay toggle -> in CDM menu
- Diffuse and Dampen were in the preset list woopsiedaisy
- Cannibalize added to racials (undeads gotta know when to eat)
- Castbar default at the top in bar setup
- New things strings hehhh
- Grid2 strings - tried to align opacity with ElvUI UFs

## 4.0.1

- Nudge guard for movers when anchored  
- Hide editmode viewer frames (ty Dan legend)  
- Shapeshifting in combat triggered a refresh that moved CDM (ty Dan x2)  
- Trinket -> Dynamic not watching CDM children (I'm stupid and lazy, Dan was busy, tasked Claude for that, seems to work okay)  

## 4.0.0

### Added
- **Installer** - one-time setup: import an NHT/FHT preset, UI scale, unitframe coloring, positions, Details! anchor, action bar layout, and ElvUI UnitFrames vs Grid2. Re-run from the Share tab.
- **Custom Groups** - icon groups for spells, special icons and items, with per-group size/position/text (cooldown, count, stacks) and smart potion/quality grouping.
- **Custom Timers** - cast-triggered static-icon timers, anchored in a Custom Group or CDM.
- **Racials to CDM** - fold racial cooldowns into the CDM viewers.
- **Share** - export/import your thingsUI config as a string, per module or w\e.
- **Grid2 Profiles** - variety of Grid2 variations with Class Colored or Dark Mode profiles (NHT, FHT Icons/Squares)
- **UnitFrame Coloring** - Class Colored or Dark Mode toggle.

### Changed
- "Positioning Tweaks" tab renamed "ElvUI QoL".
- Charge Bar and Classbar spell pickers are spec-aware, with an "Add Current Spec" button.
- Mover handling unified - live drag, lock, labels, profile-switch cleanup.

### Fixed
- CDM stack/count text no longer flickers against ElvUI's Cooldown Manager styling.
- Special bars/icons apply immediately on enable/disable.
- Custom group movers no longer linger after a profile switch.
- Grouped Special Icons fold in correctly on spell pick.