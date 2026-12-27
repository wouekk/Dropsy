# Dropsy changelog

## 0.8.4
2026-12-27.
- Searching no longer freezes the game. The work is spread over many frames, and the list appears when it is complete.
- When the game sends the details of items later, only the mobs that drop them are looked at again.
- Changing zones or settings and opening the window are lighter too, and so is the first look at an item's tooltip.
- After an update of ForeverDB its data is read during the loading screen, not a moment later while you play.

## 0.8.3
2026-12-27.
- Text that is cut off with "..." shows in full in a tooltip when you hover over it: settings, mob lists, the chosen mob, the line under the page title and the alert popup.

## 0.8.2
2026-12-27.
- Clearer name for the badge sliders in Settings: "Minimum yield per kill to show the badge".

## 0.8.1
2026-12-27.
- Names in Korean, Chinese and Cyrillic letters show properly in every window, alert and nameplate badge, whatever language your game runs in.
- Search and following ignore capitals in Cyrillic and accented names too.

## 0.8.0
2026-12-27.
- Three modes, in the side column and in Settings. Luxury is Dropsy as you know it: drops worth a lot, however rare. Sweat looks for steady gold: drops that fall often, grey vendor trash and coin. Mixed counts both.
- Sweat and Mixed show gold per hour and sort by it. You set your kills per hour. Dropsy counts fewer when a mob has few spawn points.
- Skins count when your character has Skinning.
- New settings for Sweat and Mixed: lowest price, lowest drop chance, kills per hour, badge limit, coin and skins.
- /dropsy mode luxury, sweat or mixed.
- Nothing changes until you pick another mode. The drop data is read again once after this update.

## 0.7.0
2026-12-27.
- More ways to sort. A mob's drops: by worth per kill, price, drop chance, rarity, selling speed, type or name. Mob lists: by value per kill, drop chance, best item's price or rarity, selling speed, level or name. Pick the same one again to turn the order around.
- Searching for an item lists the mobs with the best chance for it first, and shows that chance. It also finds items that don't count as valuable.
- Alerts wait their turn: a second one no longer replaces the first. The popup says how many more there are.
- Rare spawns have their own slider under Alerts. It starts at the value your badges had.
- Items in chat alerts are links you can click.
- Item tooltips name the dungeon or raid.
- The window says "Loading" in the first seconds after login.
- When something goes wrong inside Dropsy, it says so once in chat.
- /dropsy test run, tooltip and alert remove their fake mobs and prices by themselves.

## 0.6.1
2026-12-27.
- Dropsy keeps working while it reads new drop data after a ForeverDB update.
- Mobs that are already on screen when the drop data is ready now show under Nearby and set off their alert.
- A mob with no valuable drops of its own no longer shows the drops of another mob with the same name.
- Following a mob by typing its name works in any spelling, also in combat and dungeons.
- A slow seller never counts for less than its vendor price.
- Nearby lists each mob once, with the present prices.
- "Set waypoint" finds the nearest place across zones, and says so when no waypoint could be set.
- Switching off followed mobs in Polestar closes its tab. Switching it on brings it back.
- Impossible drop rates are shown as unknown, for example on the three colossi in Silithus and Scarlet Judge.
- Bosses are marked as bosses again. New Forever gear without a known quality is included.
- Hyjal Summit and The Barrow Deeps are known as raids, with their bosses. More mobs have a zone.
- "Confirmed on Forever" is only said with at least 5 drops on 20 corpses behind it.
- If ForeverDB does not load once, Dropsy keeps its last complete data and tries again at the next login.
- Switching a data source takes effect at once, also while data is being read.
- After a reset, window positions are saved again and data sources match the settings.
- "ForeverDB's full lists" really loads them, skips mobs without a known chance, and says how much space it takes.
- Smoother: item tooltips, badges in crowded dungeons, price sliders and zone changes in combat.
- Ready for patch 1.60.2. The drop data is read again once after this update.

## 0.6.0
2026-12-27.
- Pick a theme in Settings, under Look: Brown, Gray, Black or Blue. It changes at once. Brown is the default, the same look as before.
- Logos, gold for money and EllesmereUI's accent colour are the same in every theme.
- With a white or very light accent, the knob of a switch no longer disappears.

## 0.5.1
2026-12-27.
- Dropsy's own artwork is back: the gem icon in the addon list, on the minimap button and in the window. The diamond emblem and lettering of 0.5.0 are gone.
- Its own marks are back too: the orange "!" on a jackpot, the coloured dot for how fast an item sells, and the tooltip colours.

## 0.5.0
2026-12-26.
- New look, shared with Handyman: dark metal, bronze lines, gold corners, a new icon and logo.
- One window with a side column: This zone, Nearby, Following, Search and Settings. The separate options window is gone; right-click on the minimap button and /dropsy options open Settings.
- Mobs and drops show their best item's icon, and say in words where a rate comes from and how fast an item sells.
- Alert popup with buttons for Follow and See all drops, and a line that shows the time left. Clicking the popup itself works as before.
- Alerts can be switched on and off from the side column.
- Follows EllesmereUI's accent and its Custom Color background live. "Use EllesmereUI's font" is now a switch in Settings, off at first.
- New settings: window size and background strength. The Halo look is gone.
- Your settings and followed mobs are kept. Restart the game once, because there are new picture files.

## 0.4.2
2026-12-25.
- New code for placing the minimap button. Nothing works differently.

## 0.4.1
2026-12-23.
- Drop rates are weighed by how many corpses are behind them. ForeverDB lists an item seen once on one corpse as 100%; Dropsy now corrects such rates with older estimates, or shows the rate as unknown.
- ForeverDB rates from at least 5 drops on 20 corpses are marked Forever-confirmed.
- The drop index is rebuilt once after this update.

## 0.4.0
2026-12-23.
- Dropsy follows EllesmereUI's look by default: accent colour, font, outline and shadow, window backdrop and border, buttons, tabs, search box and close button; nameplate badges take its nameplate font. Changes in EllesmereUI reach Dropsy live (fonts when its options close).
- Options > Look switches back to Dropsy's own Halo look. Without EllesmereUI, Halo is used automatically.

## 0.3.1
2026-12-16.
- ForeverDB_Full is read from its own global (ForeverDBFull) when "ForeverDB full lists" is on.

## 0.3.0
2026-12-13.
- Followed mobs in Polestar's tracker: a "Dropsy: followed mobs" tab in Polestar's guide window. Polestar's arrow, target button and map pins lead to each followed mob (nearest spawn, or the dungeon's entrance), this zone's first, with its best loot, chance and price in the step. A mob stays tracked until you unfollow it.
- The tab opens when you follow a mob (Options > Polestar tracker), from the browser's "In Polestar" button or /dropsy track, follows every follow/unfollow live and comes back after /reload.

## 0.2.0
2026-12-13.
- Alert toast shows the loot at a glance: mob name, rank and level, value per kill, then its best drops (icon, item, drop chance, price), 3 lines by default (Options: 1 to 6). Hovering pauses the fade.
- Follow / unfollow mobs: click the toast, the browser's Follow button, a key binding (Key Bindings > AddOns > Dropsy) or /dropsy follow [name]. Followed mobs get a circle on their nameplate (also in combat and dungeons), "following" in the tooltip, alert every time they appear (at most once a minute) and have their own Following tab in the browser.

## 0.1.0
2026-12-13. First build.
- Real-time loot detector: valuable drops only (recipes, epics, rares, crafting mats, optional BoE greens), looked up by mob name.
- Drop data from ForeverDB (primary) and Polestar Codex (provenance, zones, instances), merged into a cached index; rates marked Forever-confirmed, estimate or unknown.
- TSM prices with fallback chain, "realistic" cap at region sale average, soulbound at vendor price.
- Sale speed from TSM region sold-per-day and sale rate; slow sellers discounted (off / light / strict).
- Mob tooltips, item "best farm" line, nameplate badges; both keep working on secret names (combat, dungeons).
- Jackpot and rare-spawn alerts (chat, sound, toast), browser (this zone, nearby, search) with waypoints, options, minimap button.
- Test mode and diagnostics: /dropsy test, /dropsy status, /dropsy probe.
