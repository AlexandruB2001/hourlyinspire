# Launch plan: Tuesday, January 5, 2027 (App Store pre-order)

Decided Dec 13, 2026: release on **Jan 5, 2027**, with an App Store **pre-order** page once Apple approves the app. The store (in-app purchases) is **off** for 1.0: build 40 already hides it in App Store downloads (`StoreFeature.inAppStoreBuilds = false`), so no new build is needed for that.

A pre-order page needs App Review approval first, and it shows the release date publicly. Moving the date earlier is easy. Moving it later notifies everyone who pre-ordered, so treat Jan 5 as a promise.

| When | Owner | Developer (Claude) |
|---|---|---|
| Dec 13 – 15 | Finish App Store Connect: version 1.0.0 page, Watch screenshot, privacy label, age rating, review contact. Pricing and Availability › Pre-Orders › release date Jan 5. Run the device test (below). | Fill in what can be filled in App Store Connect from `APP_STORE_LISTING.md`. Fix anything the test finds. |
| When ready (aim Dec 15–16) | Pick build 40 (or a fixed build), click **Submit for Review**. | Stand by for review questions. |
| 1–3 days later | Pre-order page goes live. Decide when to announce. | Switch "coming soon" to "Pre-order now" only when told. |
| Before Jan 5 | Any fixed build is uploaded, submitted and approved before the release date. | Build, upload and resubmit fixes. |
| Tue Jan 5 | The app releases by itself. Then in AdMob: link the App Store listing and request review. | Update the site's App Store link and tracker, post the launch Short and reel. |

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
7. **Store:** skipped for 1.0 (the store is off in App Store builds).
8. **Rewarded ad:** watch one and get 15 coins. TestFlight shows Google's test ads, which is expected.
9. **Midnight:** leave the app open across midnight, and the new day starts at 0 steps.

Send anything odd with a screenshot.
