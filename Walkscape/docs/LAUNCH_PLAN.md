# Launch plan: Friday, December 18, 2026 (internal)

This date is internal for now. Public posts keep saying "coming soon" until the owner decides to announce it.

App Review usually takes 1 to 2 days, but it can take longer and can reject. We submit on Monday, Dec 14 with **manual release**, so if review is fast the app waits, approved, until we release it on Friday.

| Date | Owner | Developer (Claude) |
|---|---|---|
| Thu Dec 10 – Fri Dec 11 | Device test pass (checklist below). Decide whether the store is on at launch. | IAP descriptions, launch plan, YouTube batch 10. Fix anything the test pass finds. |
| Sat Dec 12 – Sun Dec 13 | App Store Connect: review contact, Apple Watch screenshot, IAP descriptions, privacy label, age rating. | Final App Store build (version 1.0.0) with the store flag set as decided. Check the listing against this doc. |
| Mon Dec 14 | Pick the build in App Store Connect, choose "Manually release this version", **Submit for Review**. | Stand by for review questions. |
| Tue Dec 15 – Wed Dec 16 | Reply to App Review if they ask anything. | Fix and resubmit fast if rejected. |
| Thu Dec 17 | Decide whether to announce "out tomorrow". | Switch social posts from "coming soon" only when told to. |
| Fri Dec 18 | Click **Release this version**. Then in AdMob: link the app to its App Store listing and request review. | Update the site's App Store link and the tracker, and post the launch Short and reel. |

## AdMob after launch

The first denial was most likely because the app wasn't on the App Store yet and there was no developer website. Both are fixed: https://alexandrub2001.github.io is live, with `app-ads.txt` at the root (`google.com, pub-4649982849905794, DIRECT, f08c47fec0942fa0`), and it's the Marketing and Support URL in the listing.

After release:
1. AdMob › Apps › Walkscape Journey › App settings › **link to the App Store listing**.
2. Request review again. If the account itself still shows as denied, use **Appeal / Request review** on the account notice.
3. Turn on the GDPR consent message: AdMob › Privacy & messaging › European regulations.

Approval can take a few days after launch. Until then ads may not fill, and rewarded ads may say no ad is available. That doesn't block the launch.

## Device test checklist (about 20 minutes, TestFlight build 40)

1. **First launch:** allow Health access, and steps show up. Deny it on a second try (Settings › Health), and the app explains how to turn it back on.
2. **Steps:** walk a little, then reopen the app. The distance goes up and a chest appears every kilometre.
3. **Apple Watch:** steps from the Watch are counted once, not twice.
4. **Sign in with Apple:** sign in, set a username, sign out, sign back in. Coins and progress are still there.
5. **Friends (two phones or two Apple IDs):** send a request, get a push notification, accept it, and see each other on the trail.
6. **Challenges:** create one (25 coins), invite a friend, get the push, join, and see standings on both phones.
7. **Store (sandbox):** buy a bundle, restore purchases, and check that Plus shows the bonus chest.
8. **Rewarded ad:** watch one and get 15 coins. TestFlight shows Google's test ads, which is expected.
9. **Midnight:** leave the app open across midnight, and the new day starts at 0 steps.

Send anything odd with a screenshot.
