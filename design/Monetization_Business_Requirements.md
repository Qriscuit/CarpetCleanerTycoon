# Carpet Cleaner Tycoon — monetization business requirements

**Release decision · 10 December 2026.** Launch a free Android game for US adults who enjoy satisfying cleaning videos and idle tycoons. Acquire the first cohort organically. Earn revenue from two optional rewarded videos and two permanent, individually named clothing purchases. Players earn random clothing boxes by restoring rugs. The orange cleaner, manual cleaning, room upgrades, and every campaign store stay accessible through play.

**Audience for this document.** Product owns the offer and release decisions. Game design owns the economy, growth owns recruitment, and analytics owns the scorecard. Engineering and QA can find the matching SR and AT identifiers, owners, dependencies, and release checklist in the [software requirements](Monetization_Software_Requirements.md).

## What the game can sell

A player sees a real before-and-after reveal, earns a wider brush, and starts dressing their cleaner. Later they can borrow another player's cleaner for three minutes. The guest is both useful labor and a chance to see a specific item work on a real rug. When the guest leaves, the player can look up that item, earn it, or buy it if featured. **The commercial question for this launch is whether players voluntarily invite a second guest and pursue clothing they saw on the first.**

| Available in the project today | Commercial work needed for release |
| --- | --- |
| The game opens on the current rug. The free cleaner works in the foreground and yields to player touch. A starter rug pays 20 coins at an early finish (75%) or 40 at full restoration (99%). | Teach a first effective stroke, show the reveal, and measure the player's actions separately from the cleaner's work. |
| Six brush stores, 24 rotating rug designs, five room-upgrade ladders per store. The first wide brush costs 120 coins and is 44% wider. Saving three unboosted full starter payouts buys it. | Show the brush goal beside the collection goal. Introduce clothing early enough to matter before the first store expansion, which requires 250 room levels, four brush upgrades, three max-brush rugs and 2,000 coins. |
| Eight body colors, two wearable hats plus bare head, and 14 free whole outfits plus Original. Five outfits have animated effects. The wardrobe and working cleaner already render them. | Fit three independent gear slots, add ownership and functional stats, and retain the free looks as cosmetic presets for existing saves. |
| A current-rug 2× button, a reward adapter, and a ledger that accounts for coins already paid. The project exports a signed debug APK. | Supply real-player profiles, guests, production ads and Play Billing, attribution, release signing, and a Play-ready build. The initial clip should feature brushing. The hose, squeegee, and mixed debris are available in the Gym. |

The runtime and its validators are the baseline for estimates. Older designs use different opening prices and progression. [Current loop](../README.md#current-game-loop) · [Brush and mastery prices](First_Shop_Balance.md) · [Working cleaner](Level_Companion.md) · [Current wardrobe](../CarpetToy/assets/character/outfits/README.md) · [Reward adapter](../CarpetToy/scripts/reward_ad_service.gd)

### What to borrow from the reference games

- **Eatventure** introduced real helpers matched near the host's power, with an optional ad to extend the visit. Its gear design also gives lower-tier drops a purpose in making higher-tier equipment. Here, the player sees the guest and their gear before choosing the ad that *starts* the visit. Five duplicates eventually let the player choose an item, including one seen on a guest. [Developer helper update](https://www.reddit.com/r/eatventureofficial/comments/1dazrop/patches_1173_and_1174/) · [Developer gear update](https://www.reddit.com/r/eatventureofficial/comments/y3z3wr/patch_0260/)
- **Survivor.io** lists a first chapter pack at $1.99 and a growth fund at $6.99 on its US storefront. The applicable idea is timing an offer to a milestone players understand. Here, the earliest purchase context is after the starter gear introduction, when the player can inspect the piece and its effect. Our prices are hypotheses for this game. [HABBY's US storefront](https://apps.apple.com/us/app/survivor-io/id1528941310)

## Player funnel and business requirements

| ID | Moment and player promise | Accountable role | Primary launch metric |
| --- | --- | --- | --- |
| BR-01 | **Discover.** The organic clip and store page show a brush pass, a recognizable pattern, and the real reveal. Give each placement a tagged Play link. | Growth | `listing_to_install` |
| BR-02 | **Activate.** One drag changes the rug. An early finish and a full restoration both count as legitimate first reveals. Show coins and the brush goal. The first reveal precedes commercial prompts. | Game design | `first_reveal_rate` |
| BR-03 | **Equip.** The first settled campaign rug awards a guaranteed Common Cleaner Smock. Show how it affects brush width and let the player equip or return to cleaning. | Gameplay and art | `first_gear_used_rate` |
| BR-04 | **Collect.** Show progress toward a box, odds for each item, and the value of a duplicate. Each five subsequent full campaign restorations earn one box. | Economy design | `box_open_rate` |
| BR-05 | **Borrow and return.** After the starter gear introduction, preview up to three opted-in real cleaners near the host's progress. Each preview shows body color, worn pieces, abilities, and the 180-second visit. Enable players to share or withdraw their own cleaner. | Online services and gameplay | `guest_repeat_7d` |
| BR-06 | **Watch by choice.** One verified guest ad starts the selected visit. A separate video doubles the current rug's earnings once. A player who declines, cannot connect, or gets no ad can keep cleaning. | Android and commerce | `verified_reward_delivery_rate` |
| BR-07 | **Buy a known item.** The wardrobe and guest inspection show how to earn any piece. The two featured pieces also offer a permanent purchase with its exact benefit and local Play price. | Product and commerce | `paid_item_conversion` |
| BR-08 | **Evaluate the business.** Attribute revenue and costs to the correct cohort and placement. Review return visits, gear use, invitation supply, organic acquisition cost, and net revenue together. | Analytics and product | `net_revenue_per_install_d7` |
| BR-09 | **Release reliably.** Deliver all commercial features in one internally verified candidate, then recruit external testers. Keep sharing optional, support purchase recovery, and provide support and privacy controls. | Release and QA | `crash_free_sessions` |

The launch checklist pairs each row with the same numbered software requirement and acceptance suite. For example, BR-05 is implemented by SR-05 and verified by AT-05. A passing acceptance suite permits testing with players. The metrics reveal whether players value the feature. [Software requirements and acceptance suites](Monetization_Software_Requirements.md)

### Acquisition and return

1. **Before recruitment**, prepare an English US listing and an organic short built from the 15-second Pond Garden edit. The 10-second export is the closing excerpt of the same edit. Tag each post and identify each cut separately. Both assets show a real production restoration. [Pond Garden production notes and exports](marketing/satisfying_ads_v5/Production_Notes.html)
2. **After internal sign-off**, recruit adult Android testers through organic short-form posts and relevant cleaning or tycoon communities that allow recruitment. Ask whether the first gesture, first gear benefit, and guest invitation made sense. Record tester feedback separately from organic public retention and revenue.
3. **On return**, resume the unfinished rug and show progress to the next box, brush, or room makeover. After a guest departs, keep the worn item names and their acquisition routes available from the visit summary. A player can pursue a favorite even when the guest's owner is offline.

## Offers, catalog, and free progression

**Guest invite.** The host selects a real cleaner before starting the video. Reserve that appearance and loadout so the ad delivers the selected visitor. A visit grants 180 foreground seconds of help across campaign rugs. Pause the clock in menus, during videos and rug transitions, and while the app is closed. The guest works a separate lane and can contribute while the player brushes. Both cleaners use the host's normal settlement ledger. Opting in to lending is optional for borrowing. When supply is empty, continue the rug and record the unavailable opportunity. Seed the pool with consenting team members' real profiles before recruitment.

**Current-rug 2×.** Offer this placement from the earnings UI after the first reveal. Show exactly which rug it affects. A verified view doubles that rug's total settlement, including the earned portion. A 40-coin starter restoration becomes 80 total. The boost changes neither the rug count for boxes nor the number of rewards per job. Separate intent, delivery, and revenue measurements for this placement and the guest invitation.

**Clothes.** One headwear item, one top, and one pair of shoes may be equipped together. The head piece increases brush strength, the top increases brush width, and footwear increases worker walking speed. Apply the percentage to the corresponding owned-tool or movement stat. A guest's gear affects that guest. A wider brush changes the lane covered by a stroke. Demonstrate that change visually and show the numerical stat before equipping.

The following names and stat bonuses are the starting catalog for testing. The working assumptions to revisit with observed play are the bonus sizes, five-rug box cadence, rarity weights, thread exchange, and two featured prices. Show the odds of the active catalog version to every player opening a recurring box.

| Tier | Headwear | Top | Footwear | Bonus to its slot's stat | Box chance per tier | Chance for each named item |
| --- | --- | --- | --- | ---: | ---: | ---: |
| Common | Cleaner Cap | Cleaner Smock | Cleaner Shoes | +5% | 60% | 20% |
| Rare | Gardener Hat | Gardener Apron | Gardener Boots | +10% | 28% | 28/3% ≈ 9.333% |
| Epic | Aviator Cap | Aviator Jacket | Aviator Boots | +15% | 10% | 10/3% ≈ 3.333% |
| Mythic | Phoenix Crown | Phoenix Mantle | Phoenix Boots | +20% | 2% | 2/3% ≈ 0.667% |

**Earned boxes.** The starter Smock is a guaranteed award on the first settled campaign rug, including an early finish. The recurring counter begins with the next rug. Count full campaign restorations across stores regardless of who cleaned them. Each box draws one item, including owned pieces, from the table shown before opening. An owned item gives one thread. Five threads buy any single missing piece chosen by the player. On completing the collection, retire the meter and honor outstanding boxes. Show the starter grant and the random box as distinct rewards.

**Direct purchases.** Test **Rare Gardener Boots at US $1.99** and **Epic Aviator Jacket at US $3.99**, once per item. The Boots preview shows +10% walking speed and the Jacket shows +15% brush width. Offer a preview, its earned route, and its store price on the same card. Show owned state after either acquisition path. Restore legitimate purchases after reinstall. Purchase revenue comes from getting a known item sooner. Box openings and thread redemption use earned progress.

### How long does a desired item take?

These are model outputs from the launch table, measured **after** the starter rug. Each random box costs five additional full restorations. The model assumes independent rolls and an immediate five-thread exchange. For a desired item, the player reserves thread for that item. For the whole collection, they choose the rarest missing piece first.

| Goal reached | Mean random boxes | Mean additional full rugs | 90% of players reach it by |
| --- | ---: | ---: | ---: |
| A second distinct piece | 1.25 | 6.25 | 10 rugs |
| Fill either empty slot (head or feet) | 1.50 | 7.49 | 15 rugs |
| Specific Rare Gardener Boots | 6.23 | 31.14 | 50 rugs |
| Specific Epic Aviator Jacket | 8.01 | 40.07 | 55 rugs |
| One particular Mythic | 9.12 | 45.61 | 55 rugs |
| All 12 pieces | 27.74 | 138.72 | 155 rugs |

To reproduce the calculation, start with the Smock owned and zero thread. For each box, branch on the 12 exact item probabilities, add each new ownership bit or one duplicate thread, and exchange whenever thread reaches five. Carry the probability of each resulting ownership-and-thread state to the next box. Sum the probability still short of the goal before each draw for its mean, and use the first draw reaching 90% cumulative completion for the last column.

**The first pacing risk is the wait for box one.** A saved headless validation recorded 606 simulated active seconds for an untouched starter-strength rug. At that single fixture's pace, five rugs would take about **50.5 foreground minutes**. The measurement can be reproduced with the autonomous cleaner validation and its `starter_untouched_second` fixture. [Autonomous cleaner validation](../tools/validate_autonomous_cleaner.gd) · [Cleaner behavior](Level_Companion.md)

| Route to compare on phones | Economic outcome at starter prices | Pacing observation to collect |
| --- | --- | --- |
| Manual brushing, ad-free | Three base full restores fund the wide brush if the player saves the coins. Five qualifying full restores earn a random box. | Active touch time, time spent looking for remaining dirt, early finishes, first use of the wider brush. |
| Free resident cleaner, ad-free | The same full rug pays 40 coins and advances the same box counter. | Foreground cleaning minutes, fraction reaching box one, and return sessions required. |
| Three-minute guest assist | Visit time can span multiple rugs. A rug still earns at most one regular settlement and one unit of box progress. | Additional dirt actually removed, progress across rugs, and time to the next reveal at comparable brush and gear levels. |
| One 2× video after the first reveal | A 40-coin first rug plus an 80-coin second rug can fund the 120-coin brush. The second rug still advances the recurring box counter by one. | Brush purchase and use, time to next box, and subsequent voluntary use of each ad placement. |

Break out brush ownership and early finishes when comparing routes. If testers understand the reward but leave well before earning a random box, test a shorter opening cadence before increasing ad exposure.

## Revenue model and scorecard

**Daily revenue.** For each placement, multiply paid impressions by realized publisher eCPM and divide by 1,000. Add Play proceeds for each SKU after fees, taxes withheld where applicable, and refunds. Deduct operating and acquisition costs separately to obtain contribution. Reconcile actual receipts with AdMob or the selected provider and Play reports. An ad impression, verified reward, and guest arrival are three different events.

| Illustrative USD inputs per 1,000 daily active players | Low | Base | High |
| --- | ---: | ---: | ---: |
| Paid guest / 2× impressions per active player | 0.15 / 0.10 | 0.45 / 0.30 | 0.90 / 0.60 |
| Realized eCPM for each placement | $5 | $10 | $15 |
| Guest / 2× ad revenue | $0.75 / $0.50 | $4.50 / $3.00 | $13.50 / $9.00 |
| Boots / Jacket purchases in the day | 1 / 0 | 2 / 1 | 4 / 2 |
| Net Play proceeds at assumed $1.60 per Boots and $3.20 per Jacket | $1.60 | $6.40 | $12.80 |
| **Daily net receipts before operating costs** | **$2.85** | **$13.90** | **$35.30** |
| Contribution after an illustrative $4 daily operating allocation | −$1.15 | $9.90 | $31.30 |

These cases test sensitivity. At the base case's $10 eCPM, the assumed proceeds from one Boots purchase equal 160 paid ad impressions. Boots and Jacket sales each have a finite unowned audience. Track earnings by install age to see how quickly sales taper, and replace modeled inputs with US cohort observations. Include creative production, recruitment labor, and community time when reporting organic acquisition cost. For a later paid test, the break-even cost per install for a chosen payback window is observed net receipts **less attributable operating costs** per acquired install over that same window.

### Definitions and decision rules

Use US production first-opens grouped by UTC install date, game build, creative tag and acquisition source. Keep unattributed installs visible. Report unique player counts and denominators alongside rates. Separate internal accounts, license testers, test ads, and the closed-test cohort. Use Play listing aggregates for activity before install and the Install Referrer to tag the in-game journey. [Play Install Referrer](https://developer.android.com/google/play/installreferrer)

| Metric | Definition |
| --- | --- |
| `listing_to_install` | First-time store listing acquisitions divided by Play listing visitors for the same US date range, source, and listing. |
| `first_reveal_rate` | Fresh first-open players who reach any first rug reveal in their first session divided by fresh first-opens. Also report effective manual-stroke rate, early/full split, and first brush bought **and used**. |
| `first_gear_used_rate` | Starter grant recipients whose equipped piece first affects eligible work by the end of D7 divided by recipients with that observation window. Track equip alone separately. |
| `box_open_rate` | Distinct recurring box awards opened by the end of D7 divided by recurring box awards earned by the same mature install cohort through D7. Also report first random box earned per starter recipient and time to earn it. |
| `guest_repeat_7d` | First-time hosts with a second distinct guest visit started within 168 hours of first arrival divided by first-time hosts with 168 hours of follow-up. Separate unavailable supply, preview-to-invite, time actually worked, gear inspection, and purchase after inspection. |
| `verified_reward_delivery_rate` | Distinct verified completions with exactly one durable matching grant divided by verified completions, by placement. Reconcile pending and duplicate callbacks separately. Pair with offer, fill, opt-in, paid-impression, guest-arrival, and useful-work rates. |
| `paid_item_conversion` | Unique previously unowned, eligible item viewers who complete a verified purchase for that SKU by end of D7 divided by eligible viewers of that SKU in the same mature install cohort. Also report net receipts, refunds, and purchases per install. |
| `net_revenue_per_install_d7` | Net ad revenue plus net Play proceeds attributed to a mature install cohort on days D0 through D7 inclusive, divided by its first-opens. Track infrastructure cost per install separately and restate refunds as reports settle. |
| `crash_free_sessions` | Production sessions free of a crash divided by observable production sessions. Show diagnostic coverage, Android version, device class, and whether two cleaners were visible. Track freezes and reward failures separately. |

Day 1 and Day 7 retention are the shares of a mature install cohort returning on the first and seventh UTC calendar days after install. Segment by player, resident cleaner, and guest contributions to work. Also compare watchers, purchasers, and people using neither. These groups reflect player choice. A difference between them is a reason to run a controlled follow-up.

## Launch decisions and handoff

1. **Internal candidate.** Product, engineering, and QA sign off all nine acceptance suites. Demonstrate one uninterrupted ad-free path, one real two-account invitation, two separately verified ad rewards, a restored test purchase, and accurate telemetry on physical Android devices. Reconcile every test grant. Resolve save loss, incorrect charges, duplicate rewards, and reproducible release-blocking crashes before recruitment.
2. **External closed test.** Use the feature-complete build, adults in the target market, real opted-in cleaner profiles, and test ad units or registered test devices for QA. Validate Data safety and the release account's testing prerequisites. Record device behavior, guest availability, first-box pacing, and player comprehension. [Play Data safety](https://support.google.com/googleplay/android-developer/answer/10787469) · [Play testing requirements](https://support.google.com/googleplay/android-developer/answer/14151465) · [Ad testing](https://developers.google.com/admob/android/test-ads)
3. **US organic soft launch.** Switch to the production commercial configuration after release checks. Review crashes, empty guest pools, missed grants, and Play reconciliation daily. For a material defect, disable the affected offer, recover promised entitlements, and confirm the free cleaning path works. Support owns missing-reward and purchase cases.
4. **Review the first mature cohort.** Growth reports reach and installs. Product reviews first reveal, first empty slot filled, box pacing and D1/D7 return. Commerce reports both ad placements, second invitations, SKU conversion, costs, and D7 net revenue per install. Present counts and uncertainty for sparse events. If few players see a real guest, fix supply. If they preview but rarely invite again, inspect actual guest work. If they borrow and inspect but rarely buy, test benefit communication or price. Broader distribution and any paid test require a documented cohort review and a cost-per-install ceiling for the selected payback period.
