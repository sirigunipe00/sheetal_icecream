# Sheetal Ice Cream — User Training Guide

**Version:** 1.0  
**Audience:** Trainers, store staff, delivery partners, customer-support team  
**Apps covered:**

| # | App (device name) | Who uses it |
|---|-------------------|-------------|
| 1 | **Sheetal Ice Cream** | Customers |
| 2 | **Sheetal Store** | Store staff & Admins |
| 3 | **Sheetal Delivery Partner** | Delivery partners / riders |

---

## How the three apps work together

```
Customer places & pays online
        ↓
Store gets alert (buzzer) → Accept → Pack → Mark Ready
        ↓
Partner goes ONLINE near store → Accept / gets assigned
        ↓
Partner picks up → delivers → marks Delivered
        ↓
Customer tracks live → order complete
```

**Important shared rules**

| Rule | Detail |
|------|--------|
| Payment | **Prepaid online only** (Razorpay). No cash on delivery. |
| Order number | `ORD-YYYYMMDD-00001` (date + daily sequence) |
| One active order | Customer can have only **one** order in progress at a time |
| Partner search | About **5 minutes**; if no partner / store timeout → auto-cancel + refund |
| Stock | Deducted when store taps **Mark Ready** |

---

# PART A — Customer App (Sheetal Ice Cream)

## A1. Opening the app

1. Open **Sheetal Ice Cream**.
2. Splash screen shows (logo / delivery video). Tap anywhere to skip.
3. You land on **Home** with five bottom tabs:

| Tab | Purpose |
|-----|---------|
| **Home** | Browse products, search, change location/store |
| **Categories** | Browse by category |
| **Wishlist** | Saved favourites |
| **Cart** | Review items and checkout |
| **Profile** | Account, orders, addresses, support |

**Guest mode:** Browse Home and Categories without login.  
**Sign-in required for:** Add to cart, wishlist, addresses, checkout, order history.

---

## A2. Create account (Register)

1. Open **Profile** → tap **Sign In / Join** (or any prompt that opens Sign In).
2. Tap the **Register** tab.
3. Fill in:
   - **Your Name**
   - **Mobile number** (10 digits, starts with 6–9)
   - **Email**
   - **Password** (minimum 6 characters)
   - **Confirm password**
4. Tap **Create Account**.
5. Success message: **Account created successfully!**  
   You can shop immediately (no separate email-verify step in the app).

---

## A3. Sign in

1. Open Sign In screen.
2. Enter **Email** and **Password**.
3. Tap **Sign In**.
4. Message: **Signed in successfully!**

### Forgot password

1. On Sign In, tap **Forgot password?**
2. Enter email → **Send reset link**.
3. Open the email **on the same phone** and tap the reset link.
4. Set a **new password** → **Save new password**.
5. Sign in again with email + new password.

### Log out

**Profile** → scroll down → **Log out**.

---

## A4. Set delivery location

1. On **Home**, tap the **Delivering to …** row.
2. On **Select Delivery Location**:
   - Search area / city / pincode, **or**
   - Tap a city chip under **AVAILABLE DELIVERY CITIES**, **or**
   - Tap **Use current location**, **or**
   - Pick a **saved address** (if signed in).
3. If the area is serviceable, Home shows the store and a **10 minutes** style badge.
4. If not serviceable: **Store is coming soon!** → change location.

---

## A5. Select store

1. On Home, tap the **store name** row, **or** on Categories tap the store chip.
2. On **Select Store**, choose a store (distance shown).
3. Or tap **Use nearest store**.
4. Products and stock follow the **selected store**. Changing store may remove cart items that are not available there.

---

## A6. Browse and add to cart

### From Home

1. Pull down to refresh products.
2. Use search bar to filter by name.
3. Use menu chips: **All**, **Ice Cream Menu**, **Milk**, **Snacks**, **Frozen Food**.
4. Tap a product card → **Product detail** sheet.
5. Choose variant (if any), set quantity, tap **Add to cart · ₹…**.
6. Or tap **+** on the card for a quick add (multi-size opens detail sheet).

### From Categories

1. Open **Categories** tab.
2. Pick a segment pill, then a category tile.
3. Open a product and add to cart the same way.

### Wishlist

1. On product detail, tap the **heart** (must be signed in).
2. Open **Wishlist** tab to see saved items.

**Out of stock:** Button shows **Out of Stock** and cannot be added.

---

## A7. Cart and bill

1. Open **Cart** tab (or floating **View cart** strip).
2. Adjust quantity with − / +.
3. Bill shows:
   - Item subtotal  
   - **Delivery:** FREE if subtotal ≥ ₹199, else ₹25  
   - **Handling fee:** ₹5  
   - **Total**
4. If no store is available: **No Store Available** (cannot checkout).
5. Tap **Proceed to Checkout** (sign in if asked).

---

## A8. Checkout and pay (step by step)

1. Confirm **Delivery address** (or **Add Delivery Address** / **Change**).
2. Confirm **Recipient name** and **Contact phone**.
3. Payment method is fixed: **Pay online (UPI / Card / Netbanking)** via Razorpay.
4. Review order summary → tap **Place Order · ₹{total}**.
5. If another order is already active, a dialog shows that order number — finish or track it first.
6. Wait for **Preparing secure payment…** → Razorpay opens.
7. Pay with UPI / card / netbanking (methods shown depend on Razorpay Dashboard settings).
8. After pay: **Payment received! Confirming your order…**
9. Success screen **Order placed!** shows **Order No. ORD-…**
10. Options: **Track order** | **Continue Shopping** | **View in Orders**

**Do not press back or close the app while payment is in progress.**

If payment looks failed but money was deducted: open **Orders** after a minute — the app can auto-confirm from Razorpay.

---

## A9. Track order

1. From success screen tap **Track order**, **or** floating strip **Track**, **or** **Profile → Orders**.
2. Tracking screen shows stepper: **Placed → Preparing → On the way → Delivered**.
3. While waiting for a partner: **Looking for a delivery partner…** (about 5 minutes).
4. When out for delivery: map with partner location, distance, ETA.
5. Invoice icon opens **Tax Invoice** (download PDF / copy).

### Cancel order

1. On tracking, tap **Cancel order** only **before the store accepts**.
2. Confirm — paid orders get refund to the **original payment method**.
3. Cannot cancel once the store has **accepted**, or once **Out for Delivery** / **Delivered**.

### Order history

**Profile → Order history & invoices**  
Filters: All / Today / Yesterday / Last 7 Days / This Month / Custom Date.  
Active orders: **Track** + **Invoice**. Completed: **View Invoice**.

---

## A10. Profile essentials

| Action | Steps |
|--------|--------|
| Edit profile | Profile → **Edit profile** → name / phone → **Save Changes** |
| Saved addresses | Profile → **Saved addresses** → Add / Edit / Delete / Set default |
| Support | Profile → **Help & 24×7 support** → phone **+91 73000 51000**, email **chatwithus@sheetalfoodworld.com** |
| About | Profile → **About Sheetal Ice Cream** |

---

## A11. Customer statuses cheat sheet

| Status shown | Meaning |
|--------------|---------|
| Awaiting Payment | Payment not confirmed yet |
| Order Placed | Paid / placed; waiting for store |
| Preparing | Store accepted / packing |
| Out for Delivery | Partner picked up |
| Delivered | Complete |
| Cancelled | Cancelled (timeout, reject, or customer cancel) |

---

# PART B — Store App (Sheetal Store)

## B1. Who signs in where

| Role | After login you see |
|------|---------------------|
| **Store staff** | Warehouse **Orders** desk (4 tabs) |
| **Admin** | **Admin Dashboard** (4 tabs) |

Same screen: **Sign in** with store/admin email + password.  
Subtitle reminds: *Customers use Sheetal Ice Cream*.

If a login is not linked to a store: *This login is not assigned to a store. Contact Sheetal Admin.*

---

## B2. Store staff — main tabs

| Tab | Use for |
|-----|---------|
| **Orders** | Accept, pack, ready, monitor pickup |
| **Inventory** | Stock levels for this store |
| **Reports** | Today’s KPIs and shortcuts |
| **Store** | Team, Settings, Riders, History, Logout, etc. |

**Store hub tiles:** Team · Analytics · Settings · Help & Support · Riders Data · In Store Data · Top Sale · Inventory · Reports · Orders History · **Logout**

---

## B3. Start of shift (store)

1. Open **Sheetal Store** → **Sign in**.
2. Confirm warehouse name in the header.
3. Open **Store → Settings**:
   - Turn **Store Available** **ON**
   - Set **Auto-accept Orders** ON or OFF (see below)
4. Keep the **Orders** tab open and phone volume on (buzzer).

### Auto-accept

| Setting | If nobody taps within ~60 seconds |
|---------|-----------------------------------|
| **OFF** | Order is **cancelled** for the customer |
| **ON** | Order is **accepted** automatically |

---

## B4. New order — accept or reject (step by step)

1. New order appears under **Orders → Preparing**.
2. **Buzzer loops** and a **60-second countdown** shows on the card.
3. Open the card or **Order Details**.

### Accept

1. Tap **Accept**.
2. Buzzer stops for that order.
3. Message like *Order accepted. Moved to Preparing.*
4. You can **Print** / **Download** invoice after accept.
5. Start packing the items.

### Reject

1. Tap **Reject**.
2. Choose a reason:
   - Stock unavailable  
   - Item not available  
   - Store is closed  
   - Cannot prepare this order  
3. Order leaves your queue. In some cases it may **move to another store**.

---

## B5. Pack and mark ready

1. After accept, pack all items.
2. Tap **Mark Ready (Deducts Stock)**.
3. Stock is reduced automatically.
4. Order moves to the **Ready** tab (waiting for partner pickup).
5. Optionally assign a rider: **Assign online rider…** (only online, approved riders). Once assigned, the rider is locked on that order.

Store does **not** tap “hand off”. When the partner picks up in their app, the order moves to **Picked Up** (out for delivery). Watch until **Delivered** (then it appears in **Orders History**).

---

## B6. Inventory & restock (store)

### View stock

**Inventory** tab → search / filter **All · In stock · Low · Out**.

### Restock or add product

1. Open **Store → In Store Data**.
2. **Restock Existing:** search/scan product → enter qty → save.  
   **or** **New Product:** barcode, name, category, price, opening stock.
3. Check recent **stock logs** on the same screen.

---

## B7. Riders (store)

1. Open **Riders Data** (or orange banner when a new partner registers).
2. Review documents / details.
3. **Approve** or **Reject** the partner (KYC).
4. Only **approved** partners can go ONLINE and receive orders.

---

## B8. Store reports & history

| Screen | What to check |
|--------|----------------|
| **Reports** | Orders today, preparing count, low stock, revenue-style KPIs |
| **Analytics** | Today / 7 days / 30 days |
| **Top Sale** | Top products |
| **Orders History** | Finished orders: Delivered / Cancelled / Rejected |

---

## B9. End of shift (store)

1. Finish or hand over open orders.
2. Optionally turn **Store Available** OFF if closing.
3. **Store hub → Logout** (buzzer / keep-awake stop).

---

## B10. Admin training

### Admin tabs

| Tab | Purpose |
|-----|---------|
| **Dashboard** | Network stats: pending, completed, cancelled, revenue, per-store sales |
| **Orders** | All-store orders, notifications bell, accept/reject help, status override |
| **Stores** | Create/edit warehouses and store login credentials |
| **More** | Inventory/Stock, Reports, profile, logout |

### Create a store (admin)

1. **Stores → Add Store**.
2. Enter name, address, lat/long, GSTIN.
3. Set **Store App Login Credentials** (email/password; can **Generate**).
4. Toggle **Active (accepting orders)** and **Central / Fallback Warehouse** if needed.
5. **Save Warehouse** → **Copy Credentials** and share with store staff.

### Admin order help

1. Open **Admin Orders**.
2. Use the bell for **Order Notifications**.
3. Accept/Reject on behalf of a store when needed.
4. Override status if required: Placed → Preparing → Out for Delivery → Delivered → Cancelled.
5. Open **Invoice** when needed.

### Cross-store stock

**More → Inventory / Stock** → pick store → adjust Add / Reduce / Set quantity + reason → view **Stock history**. Can **Add catalogue product**.

### Admin reports

**More → Reports** → choose date range / store → review / copy CSV.

---

## B11. Store order stages cheat sheet

| Tab / stage | Meaning |
|-------------|---------|
| Preparing (pending) | Need Accept / Reject within ~60s |
| Preparing (accepted) | Packing in progress |
| Ready | Packed; waiting for partner |
| Picked Up | Partner out for delivery |
| History | Delivered / Cancelled / Rejected |

---

# PART C — Delivery Partner App (Sheetal Delivery Partner)

## C1. First-time registration

1. Open **Sheetal Delivery Partner**.
2. On **Partner Sign In**, tap **Register as Delivery Partner**.
3. **Step 1 — Details:** name, mobile, email, password, **select nearest store**.
4. **Step 2 — Documents:** upload licence, RC, ID, PAN, etc.
5. Submit for store verification.
6. Wait on **Waiting for admin approval** (use **Refresh status**).
7. If rejected: read reason → **Update & resubmit**.
8. Only after **Approved** (+ phone verified) can you go ONLINE.

Returning partners: **Partner Sign In** with email + password. Forgot password works like the other apps (reset link on the same phone).

---

## C2. Start of shift

1. Sign in.
2. Open **Home**.
3. Tap toggle to **ONLINE**.
4. Allow **Location** and **Notifications** when asked.
5. Header should show: **Online · new orders will alert you**.
6. Move to within about **1 km** of your assigned store (**Go to Store** opens maps if you are outside the zone).

**Rules**

- Offline partners are **not** notified of new orders.
- You cannot go OFFLINE during an active delivery — finish first.
- Only **one** delivery at a time.

---

## C3. Receiving an order

Orders appear when you are **ONLINE**, **inside store zone**, and **not already on a delivery**.

| How it appears | What to do |
|----------------|------------|
| Home card **NEW ORDER REQUEST** | Review → **Accept Order** or **Decline** |
| Full-screen **NEW ORDER** | **ACCEPT** or **REJECT** |
| Phone notification | **ACCEPT** / **REJECT** from the alert |
| Store-assigned | Notification *Order assigned to you* → open app (no accept/reject) |

Pull down on Home to refresh. Outside zone: card **OUTSIDE STORE ZONE** → **Go to Store**.

---

## C4. Delivery flow (step by step)

### Step 1 — Reach store

1. Open the active order on **Home** (or **Order detail**).
2. Navigate to store (**Navigate to store** / **Call store** if needed).
3. At the store, tap **Reach Store**.

### Step 2 — Collect order

1. Wait until store has marked the order packed (*Waiting for store to mark order packed* if still packing).
2. Check off **Order Items** (or **All Received**).
3. Tap **Pickup Order** (on Order Details: **Order picked up**).
4. Order status becomes **On the way**.

### Step 3 — Go to customer

1. Tap **Navigate** (Google Maps) and/or **Call**.
2. On arrival, tap **Reached Customer Location**  
   (May auto-advance when within ~250 m of the drop).

### Step 4 — Handover

1. Confirm parcel with customer.
2. Tap **Handover Parcel** (or **Mark delivered** on Order Details).
3. Success: *Order #… delivered! ₹… added to today's earnings.*
4. Trip appears in **History**. Stay ONLINE for the next order.

**Do not collect cash.** Bill shows **Paid online** — customer already paid.

---

## C5. Earnings

| Item | Detail |
|------|--------|
| Rate | **₹10 per km** (store → customer) |
| Where shown | Home **Earned**, order cards, **History**, **Profile → Rate Card** |
| Examples | 2 km = ₹20 · 5 km = ₹50 |
| Settlement | Tracked in-app for reference; payout outside the app (bank/UPI from registration) |

---

## C6. History and Profile

### History

- Total trips, today’s count, earned today.
- Each trip: customer, order #, address, km, ₹ earning.
- Pull to refresh.

### Profile

- Name, approval badge, Online/Offline display, Today / Earned Today.
- **Rate Card**, personal & vehicle details, duty status.
- **Log out** → confirm (stops new requests).

ONLINE/OFFLINE is controlled on **Home**, not Profile.

---

## C7. End of shift (partner)

1. Finish any active delivery.
2. Toggle **OFFLINE** on Home.
3. Optional: **Profile → Log out**.

---

# PART D — Full order walkthrough (all 3 apps)

Use this in a live training demo with one phone per role.

| Step | Who | Action |
|------|-----|--------|
| 1 | Customer | Set location → select store → add items → Cart → Checkout → Pay on Razorpay |
| 2 | Customer | Note **Order No. ORD-…** → open Track |
| 3 | Store | Buzzer → **Accept** within 60s |
| 4 | Store | Pack → **Mark Ready (Deducts Stock)** → optional assign rider |
| 5 | Partner | **ONLINE** near store → Accept / get assigned |
| 6 | Partner | **Reach Store** → check items → **Pickup Order** |
| 7 | Customer | Tracking shows **Out for Delivery** + map |
| 8 | Partner | Navigate → **Reached Customer** → **Handover Parcel** |
| 9 | Store | Order under Picked Up then History as Delivered |
| 10 | Customer | Status **Delivered** → open Invoice PDF |

---

# PART E — Trainer FAQ

**Q: Why do all Razorpay methods (card, netbanking, UPI) show?**  
A: Controlled in **Razorpay Dashboard → Payment methods**, not inside the customer app.

**Q: Customer cannot place a second order?**  
A: Only one active order allowed until Delivered or Cancelled.

**Q: Store missed the 60-second window?**  
A: With Auto-accept OFF → cancelled for customer. With Auto-accept ON → accepted automatically.

**Q: Partner sees no orders?**  
A: Check ONLINE, location permission, inside ~1 km store zone, approved status, and that no other delivery is active.

**Q: Stock wrong after packing?**  
A: Mark Ready deducts stock. Fix via **In Store Data** (store) or Admin **Inventory / Stock**.

**Q: Refund after cancel?**  
A: Paid online cancels refund to the original method. Customer sees refund status on the order.

**Q: Support contacts (customer)**  
A: Phone **+91 73000 51000** · Email **chatwithus@sheetalfoodworld.com**

---

# PART F — Suggested training agenda (half day)

| Time | Module | Focus app |
|------|--------|-----------|
| 20 min | Ecosystem + rules (ORD number, prepaid, one order) | All |
| 40 min | Customer: register → browse → pay → track → cancel/invoice | Customer |
| 40 min | Store: shift start → accept/reject → mark ready → inventory → riders | Store |
| 20 min | Admin: stores, credentials, orders, stock, reports | Store (Admin) |
| 40 min | Partner: register/approval → online → full delivery → earnings | Partner |
| 30 min | Live end-to-end demo (Part D) | All three phones |
| 20 min | FAQ + edge cases (no store, outside zone, payment retry) | All |

---

*Document prepared for Sheetal Ice Cream operations training. Update this guide when app labels or business rules change.*
