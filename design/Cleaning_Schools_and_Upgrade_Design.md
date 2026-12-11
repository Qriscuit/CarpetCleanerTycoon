# Cleaning schools and upgrade progression

Design revision, 23 October 2026.

The target design has two cleaning schools with three levels each. Players begin with modest equipment, learn distinct material interactions, improve their tools, and discover which room purchases give the strongest increase in carpet earnings. School 2 uses **soften, scrub, squeegee** as its complete cleaning loop. Purple liquid gives that school a fictional material challenge; the piezoelectric hammer gives crystals a powerful final upgrade.

This is the next gameplay design, separate from the implemented six brush stores described in [Game Systems Reference](Game_Systems_Reference.md). The level layout, new materials, autonomous companion and authored economy below require implementation. Steam remains undecided and has no required role in these six levels. Numerical examples are proposed tuning values.

## Schools levels and carpets

A **school** teaches a family of cleaning problems. A **level** is an owned workshop with its own room investments, equipment offers and sequence of carpet jobs. A **carpet** is one paid job within that level. The first three target levels teach solid debris; the next three teach bonded grime and liquid removal. Existing store identifiers and saves need an explicit mapping when this design is implemented.

| School | Level focus | Equipment progression | Carpet progression |
| --- | --- | --- | --- |
| Debris Clearing | 1 Break | Hammer, with shared collection tools | Crystals only at first; isolated formations become readable clusters |
| Debris Clearing | 2 Sweep | Large brush; retained hammer | Dirt, sticks and crumbly mud dominate; crystals return as brush obstacles |
| Debris Clearing | 3 Lift | Lint roller; retained brush and hammer | Hair tufts dominate; the closing jobs deliberately combine all three material families |
| Deep Washing | 1 Soften | Starter hose, basic wet brush and basic squeegee; hose improvements lead | Ordinary bonded mud teaches the complete wet loop |
| Deep Washing | 2 Scrub | Soap-dispensing scrubber and its improvements | Sticky grime needs agitation; a simple purple ribbon appears after the ordinary loop is understood |
| Deep Washing | 3 Expel | Squeegee improvements, including broader and better-directed collection | Purple ribbons become a main challenge; later jobs combine ordinary grime, ribbons and selected solid debris |

Every wet level can finish its carpets from the start. Its three verbs remain available while one tool receives the main spotlight. Essential equipment arrives with the level; upgrade purchases improve its effectiveness. The old hammer, brush and roller remain useful whenever their materials appear.

## Material changes and collection

Solid debris includes loose dirt, tangled hair and attached crystal formations. Bonded grime coats the fibers or sits within the pile. Crumbly mud belongs to the debris family; mud adhered to the fibers belongs to washing.

| Material | Preparation or release | Collection |
| --- | --- | --- |
| Crystal | Hammer fractures the intact formation into loose shards | Vacuum small fragments; carry larger pieces to the garbage can |
| Loose dirt and sticks | Brush gathers scattered material into accessible piles | Vacuum fines; pick up large debris and put it in the can |
| Hair | Roller pulls strands free and retains them | Lifted hair counts as collected; putting the roller away plays a short peel-and-dump animation into the can |
| Bonded mud | Water softens it; wet brushing releases it into brown water | Squeegee dirty water into the collection area |
| Sticky grime | Wetting and the soap scrubber release it into dirty foam | Rinse as needed, then squeegee the released liquid |
| Purple liquid | Wetting activates a connected ribbon; scrubbing drives it along its route | Expel the accumulated liquid and squeegee the remaining water |

Breaking and loosening change the problem. Waste stays readable until it is collected. Collection should be a short payoff: broad vacuum pickup, a few substantial objects to carry, and visible liquid gathering ahead of the blade. Tiny leftovers resolve within generous completion tolerances.

The garbage can is both a physical destination and one possible room earnings ladder. A larger visual can does not introduce a mandatory capacity or emptying timer.

## Tool contact and crystal obstacles

The selected player tool appears when the mouse or finger presses and lifts out of view on release. Selection persists between strokes. Tool buttons remain available, and the working head is offset from the finger so its contact is visible. Pausing or opening an upgrade offer suspends work.

An intact crystal physically stops the contacting part of the brush. Compressed bristles, a small impact and a distinct clack explain the obstacle. The player can work around it or switch to the hammer. Broken shards immediately become movable debris. The tool follows a reachable contact position instead of jumping through the obstruction when the finger moves beyond it.

The hammer supports a tap for one strike and paced repeat strikes while held. The roller gathers tufts along a stroke. Both begin with forgiving contact areas and gain better coverage and efficiency through upgrades.

## The wet cleaning loop

The full sequence on a mixed carpet is:

**Clear solid obstacles, soften bonded grime, scrub it free, rinse when needed, and squeegee the dirty liquid into collection.**

These are local material dependencies. A player can complete one patch before starting another. Rinsing is needed where dirty foam obscures or retains released grime; ordinary wet dirt can go directly to extraction. Wetting alone leaves a wet, dirty carpet. Scrubbing creates dirty water or foam. Squeegeeing provides the clear visual reveal and removes the released material.

Hose improvements affect coverage, deposition and how quickly soil becomes workable. Scrubber improvements affect working width, agitation and how efficiently material releases. Squeegee improvements affect how much water the blade gathers and how reliably a stroke carries it toward collection. Each improvement must be visible in use.

## Purple liquid

The working name is **violet ooze**. It looks ominous through dark veins, an iridescent purple surface and subtle pulses. It is a fictional contaminant with a clear cleaning rule.

An introductory patch forms one broad, connected ribbon from an interior tail to an outlet near the carpet edge. Water loosens the ribbon and makes its direction readable. The scrubber starts at the tail and drives a purple bulge toward the outlet, exposing clean fibers behind it. The player must work along the entire connected length before the accumulated ooze can leave.

This is one connected sweep with a persistent advancing front. Contact farther down the route cannot erase the untreated portion or teleport the bulge. Generous overlap accepts natural brush strokes; a brief lift holds the front so the next stroke can resume there. Reversing or pausing preserves completed work. The difficulty comes from following and clearing the route.

At the outlet the bulge gathers into a purple puddle on the carpet near its edge. The squeegee carries that puddle and residual dirty water off the carpet into collection. The job accounts for both release and collection, so a scrubbed route with purple liquid still on the carpet remains unfinished.

Later ribbons can bend, widen or have two clearly connected feeder branches. Each feeder must be driven to the junction before the combined bulge advances down the shared outlet. Begin with simple routes and introduce branches deliberately. The companion can work on a separate feeder or collect liquid behind the player.

Scrubber upgrades make the route easier to work: broader contact, faster release and a larger accepted overlap around bends. A proposed final scrubber effect sends a visible purge pulse along the already worked portion of the ribbon, carrying loosened residue forward. Untreated sections still need player or companion contact.

## Tool upgrades and the piezoelectric hammer

Each level gives its main tool a weak starter, useful early improvements, a strong working form and a distinctive final upgrade. Coverage and strength should improve early; the final tier should change the interaction. Retain purchased tool power on later mixed carpets and when revisiting earlier levels.

The hammer's final upgrade is **Piezoelectric**. A strike deals its main damage to the selected crystal and sends visible electrical lines to every other intact crystal on the carpet. Those other crystals each receive a smaller amount of damage.

For a first tuning example, a strike deals 100 damage to its target and 20 to each other intact formation. These are illustrative values. Each formation receives at most one electrical hit from that strike, and secondary hits do not generate further strikes. The target receives the main hit once. Broken shards receive no crystal damage.

Show the direct impact first, then the arcs and synchronized crack changes. A weak formation can shatter from an arc; a stronger formation visibly advances toward breaking. With N intact formations, the example's total damage is 100 + 20 times (N minus 1). Dense crystal jobs therefore become especially satisfying after the upgrade.

Authored crystal counts keep the reaction readable. Later challenges can use larger, visibly distinct formations and mixed cleanup work. Retain the capstone's advantage on familiar formations, and provide several paid carpets to enjoy it before leaving the level. Repeated damage and cosmetic fragments cannot generate repeated cleaning rewards.

Possible final effects for the other tools should follow the same rule: visibly improve an existing action. A brush might carry a broad, coherent debris wave; a roller might lift connected hair tufts in one strip; a hose might sustain a wide soaking fan; a squeegee might gather small neighboring liquid pools into its main flow. These effects remain proposals until their feel is tested.

## Room earnings and changing returns

Room investments add to the selected level's carpet quote. Tool investments change the time and effort needed to finish a carpet. Combining stronger earnings with faster work creates the investment decision.

Use authored price and incremental payout sequences for each room ladder. Each ladder has modest steps, efficient purchases and larger value milestones at different points. A room category that is attractive early can have a slower next purchase while another category becomes attractive. Values remain deterministic within the level and visible before purchase.

For a room upgrade, **simple payback in full-clean carpets equals price divided by the additional full-clean coins per carpet**. This uses only the additional income created by that purchase. Spending 40 coins for an extra 8 per carpet repays the cost through that extra income after five full cleans. It does not return the purchase price immediately.

### Proposed small example

The example begins at 40 coins per fully cleaned carpet. Every gain below is an additive, permanent increase in that level. Only the next tier in each ladder is purchasable. Even full-clean gains keep the existing half-value early payout in whole coins.

| Offer | Price | Added coins per full carpet | Simple payback in full carpets |
| --- | ---: | ---: | ---: |
| Floor 1 | 40 | 8 | 5 |
| Floor 2 | 160 | 8 | 20 |
| Garbage can 1 | 40 | 4 | 10 |
| Garbage can 2 | 72 | 12 | 6 |
| Walls 1 | 56 | 4 | 14 |
| Walls 2 | 80 | 10 | 8 |
| Window 1 | 108 | 6 | 18 |
| Window 2 | 96 | 16 | 6 |

Choosing the shortest currently available simple payback gives Floor 1, Can 1, Can 2, Walls 1, Walls 2, Window 1, Window 2, then Floor 2. This demonstrates changing offers, rather than proving the fastest overall route. Current cash, saving toward a future tier, remaining carpets and tool speed can favor another purchase order. In particular, buying a modest step to reach its strong following tier can beat choosing on the next offer alone.

Show the next offer's price, added payout and resulting total carpet quote. Let the player inspect the following milestone so planning is possible. The game should present clear numbers and let the player judge the return. The design comparison can calculate payback explicitly without requiring another number on every in-game offer.

Give each level a different authored pattern. A garbage can can offer a cheap early step and a strong second tier; a window can have a larger mid-level payoff. Repeatedly buying one category exposes its next offer rather than increasing another category's price. Room visuals change at real renovation milestones.

### Tool value and carpet speed

For illustration, a 30-coin carpet taking 60 seconds produces 30 coins per minute. A 60-coin tool upgrade that reduces the full cycle to 50 seconds produces 36 coins per minute. The extra 6 coins per minute repays that upgrade in 10 minutes. At 60 coins per carpet, the same time improvement adds 12 coins per minute and repays it in 5 minutes.

These timings are assumptions for comparison. Actual cycle time includes collection and carpet handling, and the benefit depends on how often the tool's material appears. Measure both representative and mixed jobs before setting prices. Model room upgrades using the actual early-finish/full-clean mix as well; the full-clean examples above assume every carpet earns its full quote.

## Proposed mastery and the reason to keep upgrading

A proposed change to the existing mastery gates is to require demonstrated cleaning actions, the primary tool's final upgrade and several enjoyable carpets using it, including a mixed-material exam. Room progress could use an aggregate renovation milestone so the player has choices about which ladders to develop, with every room cap as an optional completion goal. This progression change remains a proposal to playtest alongside the new economy.

Owned workshops remain visitable and retain their local investments and exact unfinished job. Returning uses their improved quotes and retained tools. Preview the next level's entry equipment and earning opportunity before the player pays to travel. Near departure, optional local upgrades should make their local scope clear so players can decide whether to keep investing or move on. Returning itself grants no income.

The final room budget and level earning ceiling must be authored together. Check the sum of all permanent gains against the intended maximum quote, and check the best, ordinary and deliberately poor purchase routes. A slower route must still progress without a reset. Avoid a single category winning throughout a level; equally, every lower-return step needs a readable purpose such as access to a stronger milestone or an optional visual completion goal.

## Independent companion

The little guy works on the carpet independently, using a tiny brush, grinder, vacuum and wet tools. His grinder performs the same release action as the hammer. His cleaning obeys the same material readiness and collection rules as player work.

He chooses a useful patch outside the player's current working area. While the player breaks a formation, he can gather shards; while the player sweeps, he can grind a blocking crystal; while the player scrubs a ribbon, he can work another feeder or squeegee released liquid. He changes tasks when the player takes over his patch and keeps working while the player lifts their finger during normal play. Menus, focus loss and application pause suspend both workers.

Let the player experience the first example of a new interaction, then allow him to use his corresponding equipment. His work contributes to the same carpet progress and single quoted reward. He provides visible help on the active job; automation elsewhere and offline production are separate design decisions.

## Carpet variation and implementation order

Control material frequency, quantity, placement and difficulty separately. First encounters use guaranteed compositions; later jobs vary within the level's theme. Crystal blockers have their own count budget because a small obstruction can dominate tool switching. The end of the third debris level and the final washing level deliberately combine learned interactions. Generate each job's material plan on arrival so the player can see a stable finish line.

Implement a small playable slice in this order:

1. Add crystal states, hammer contact, brush obstruction and debris collection on one rug.
2. Add the first level's tool ladder and piezoelectric final tier, with several showcase rugs.
3. Add hair/roller work and authored mixed debris jobs.
4. Connect the existing hose and squeegee to a wet brush and real soften/scrub/collect states.
5. Add one purple ribbon before introducing branches or its upgrade effects.
6. Replace the shared room growth pattern with authored offers and run purchase-route comparisons.
7. Give the companion real tasks against those same material states.

Gameplay checks and exports must use the pinned Godot 4.7.2 stable Mono toolchain. Run gameplay validation with `-- --shop-test` so design experiments do not alter the player's real save.
