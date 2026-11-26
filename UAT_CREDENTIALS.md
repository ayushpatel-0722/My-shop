# My-Shop – UAT Environment Credentials & Details Directory

> **Environment**: UAT (User Acceptance Testing)  
> **Firebase Project**: `myshop-8bd4d`  
> **Auth Domain**: `myshop-8bd4d.

Run App:
flutter run --flavor uat -t lib/main_uat.dart

firebaseapp.com`  
> **Realtime Database**: `https://myshop-8bd4d-default-rtdb.firebaseio.com`  
> **Supabase Storage**: `https://ulroxhcngufjxcjasqhd.supabase.co`  
> **Web App Preview URL**: `https://myshop-8bd4d.web.app`  

---

## Table of Contents

1. [Authentication Architecture & Flow](#1-authentication-architecture--flow)
2. [Active Live Companies & Admin Credentials (UAT Firestore)](#2-active-live-companies--admin-credentials-uat-firestore)
   - [Store 1: Masala Mart (Spices & Groceries)](#store-1-masala-mart-spices--groceries)
   - [Store 2: Coffee House (Beverages & Coffee)](#store-2-coffee-house-beverages--coffee)
   - [Store 3: Woodnest Living (Furniture & Decor)](#store-3-woodnest-living-furniture--decor)
   - [Store 4: Electronics (Gadgets & Appliances)](#store-4-electronics-gadgets--appliances)
3. [Company Employees Directory (UAT)](#3-company-employees-directory-uat)
4. [Shopper / Customer Test Accounts (UAT)](#4-shopper--customer-test-accounts-uat)
5. [In-Memory Mock Test Accounts (`USE_MOCK_DATA=true`)](#5-in-memory-mock-test-accounts-use_mock_datatrue)
6. [Cloud Infrastructure & Storage Buckets](#6-cloud-infrastructure--storage-buckets)
7. [Step-by-Step Login Instructions](#7-step-by-step-login-instructions)
   - [Admin Login Flow (2-Step Process)](#admin-login-flow-2-step-process)
   - [Employee Login Flow](#employee-login-flow)
   - [Switching Roles from Inside the App](#switching-roles-from-inside-the-app)
   - [Registering a New Company](#registering-a-new-company)

---

## 1. Authentication Architecture & Flow

My-Shop employs a secure **two-step tenant-isolated authentication** model:

```
[ Step 1: Tenant Resolution ]
  Company Name + Company Password
         │
         ▼ (Company verified & locked)
[ Step 2: Personal Identity ]
  Admin / Staff Email + Admin Password
         │
         ▼
[ Admin Dashboard / Shell ]
```

- **Step 1 (Tenant Resolution)**: Prevents credential stuffing by verifying that the user knows the company tenant credentials. Stored as salted `PBKDF2-HMAC-SHA256` hashes in Firestore (`pbkdf2-sha256$10000$<salt>$<hash>`).
- **Step 2 (Personal Authentication)**: Standard Firebase Authentication via Email and Password. Once authenticated, the user profile is linked to `companies/{companyId}/admins/{uid}` or `companies/{companyId}/employees/{uid}`.

---

## 2. Active Live Companies & Admin Credentials (UAT Firestore)

### Store 1: Masala Mart (Spices & Groceries)
*Fully provisioned active store with 4 categories, 30 products, promotional banners, and active vouchers.*

| Property | Details |
|---|---|
| **Company Name** | `Masala Mart` |
| **Company ID** | `masala-mart` |
| **Slug** | `masala-mart` |
| **Store Category** | `Grocery / Spices & Cooking Ingredients` |
| **Company Password** | `Ayushpatel@112428@` |
| **Store Address** | `Plot 42, Spices Market, Ring Road, Unjha, Gujarat 384170, India` |
| **Minimum Order Amount** | `₹600.00` |
| **Delivery Types** | `Home Delivery`, `Self Pickup` |
| **Handling / Delivery Time** | `15 mins handling` / `45 mins delivery` |
| **Rating & Status** | `4.95 ⭐` (86 reviews) • `Active` • `Verified` |

#### Admin Accounts:
- **Admin 1 (Primary Owner)**:
  - **Name**: `Ayush Patel`
  - **Email**: `ayushpatel112428@gmail.com`
  - **Password**: `Ayushpatel@112428@`
  - **Mobile**: `9876543210`
  - **UID**: `1BGVxUYvdLhB1wHXPZTOz5ChwNz2`
  - **Role**: `admin`

#### Store Offerings:
- **Categories**: Whole Spices, Blended Masalas, Powdered Spices, Specialty Cooking Ingredients
- **Sample Vouchers**: `SPICE10` (10% off min ₹999), `WELCOME100` (₹100 off min ₹1200)

---

### Store 2: Coffee House (Beverages & Coffee)
*Artisanal coffee and beverage store with 3 categories and 20 handcrafted products.*

| Property | Details |
|---|---|
| **Company Name** | `Coffee House` |
| **Company ID** | `coffee-house-shop` |
| **Slug** | `coffee-house` |
| **Store Category** | `Coffee & Beverages` |
| **Company Password** | `Ayush@112428@` *(also accepts `Mayur@07@`)* |
| **Store Address** | `101 Coffee Street, Ahmedabad, Gujarat 380015, India` |
| **Minimum Order Amount** | `₹200.00` |
| **Delivery Types** | `Home Delivery`, `Self Pickup` |
| **Handling / Delivery Time** | `20 mins handling` / `35 mins delivery` |
| **Rating & Status** | `4.9 ⭐` (48 reviews) • `Active` • `Verified` |

#### Admin Accounts:
- **Admin 1 (Primary)**:
  - **Name**: `Ayush Kumar`
  - **Email**: `work.ayushkumar112428@gmail.com`
  - **Password**: `Ayush@112428@`
  - **Mobile**: `9876543210`
  - **UID**: `cilcNfsgkea6sbbYAYAq9d5A2wv1`
  - **Role**: `admin`
- **Admin 2**:
  - **Name**: `Mayur Patel`
  - **Email**: `mayurpatel07@gmail.com`
  - **Password**: `Mayur@07@`
  - **Mobile**: `9825012345`
  - **UID**: `7iVET2m3C2ZeFuJdKVgxXCwPwtj2`
  - **Role**: `admin`

#### Store Offerings:
- **Categories**: Coffee Powder, Coffee Beans, Instant Coffee
- **Sample Vouchers**: `COFFEE10` (10% off), `BREW50` (₹50 off)

---

### Store 3: Woodnest Living (Furniture & Decor)
*Craft furniture and home living decor store.*

| Property | Details |
|---|---|
| **Company Name** | `Woodnest Living` |
| **Company ID** | `hvMiv18Ye5rzhm5ADmHu` |
| **Slug** | `woodnest-living` |
| **Store Category** | `Furniture and Home Decor` |
| **Company Password** | `secret-pass` *(Stored as salted PBKDF2)* |
| **Store Address** | `Plot 24, Furniture Market, Ashram Road, Ahmedabad, Gujarat 380009` |
| **Store Phone** | `8200446981` |
| **Minimum Order Amount** | `₹2,000.00` |
| **Delivery Types** | `Home Delivery`, `Self Pickup` |
| **Status** | `Active` |

#### Admin Accounts:
- **Admin 1**:
  - **Name**: `Ayush Kumar`
  - **Email**: `ayushpatel.072203@gmail.com`
  - **UID**: `f5Nrrtrrs4emNUufXQEzJSZSUVC3`
  - **Role**: `admin`
- **Admin 2**:
  - **Name**: `Ayush`
  - **Email**: `ayushpatel112428@yopmail.com`
  - **UID**: `AXZVrWm5VmYvUVt5JBoJETWHG3N2`
  - **Role**: `admin`

---

### Store 4: Electronics (Gadgets & Appliances)
*Smart electronics, gadgets, and accessories store.*

| Property | Details |
|---|---|
| **Company Name** | `Electronics` |
| **Company ID** | `23b6f397-72ce-4d4b-8b45-00b84baec7c9` |
| **Slug** | `electronics` |
| **Store Category** | `Electronics & Gadgets` |
| **Company Password** | `ELE@121` *(Stored as salted PBKDF2)* |
| **Status** | `Active` |

#### Admin Accounts:
- **Admin 1**:
  - **Name**: `Electronics Admin`
  - **Email**: `el2468@yopmail.com`
  - **Password**: `el@2468`
  - **UID**: `R7xbdo2gG4dFF48IACKPC0Lwkhy1`
  - **Role**: `admin`

---

## 3. Company Employees Directory (UAT)

Employees are assigned role-based permissions (`Picker`, `Packer`, `Dispatcher`, `Cashier`, or `Manager`) under `/companies/{companyId}/employees/{uid}`:

### Employees under Woodnest Living (`hvMiv18Ye5rzhm5ADmHu`):
| Employee Name | Email | Role | Permissions |
|---|---|---|---|
| **Pooja Packer** | `testpacker123@yopmail.com` | `Picker` | Can pack orders, checklist verification |
| **Dev Dispatcher** | `testdispatch123@yopmail.com` | `Dispatcher` | Can dispatch, manage driver handoff |
| **Mayur** | `mayur123@yopmail.com` | `Manager` | Order oversight, manager access |
| **Cash Cashier** | `testcashier123@yopmail.com` | `Cashier` | Payment verification, register handling |
| **Employee 01** | `testemp123@yopmail.com` | `Picker` | Order picking and packaging |

### Employees under Electronics (`23b6f397-72ce-4d4b-8b45-00b84baec7c9`):
| Employee Name | Email | Role | Permissions |
|---|---|---|---|
| **Raj Joshi** | `raj121@yopmail.com` | `Manager` | Full store employee supervision |

---

## 4. Shopper / Customer Test Accounts (UAT)

Shoppers authenticate via mobile OTP or email in the user flow:

| User Name | Email / Mobile | Role | Notes |
|---|---|---|---|
| **Rohan Buyer** | `woodnest.buyer01@yopmail.com`<br>Mobile: `9898012345` | `user` | Saved test shopper with order history |
| **Shopper Test 1** | Mobile: `8905657885` | `user` | Has saved address in Naroda, Ahmedabad |
| **Shopper Test 2** | Mobile: `8200446981` | `user` | Active mobile user |
| **Default Test Shopper** | Mobile: `9876543210` | `user` | Standard test shopper |

---

## 5. In-Memory Mock Test Accounts (`USE_MOCK_DATA=true`)

When running with `--dart-define=USE_MOCK_DATA=true` or during unit/widget test runs, the app uses in-memory mock repositories:

### Mock Company 1: GreenLeaf Organics
- **Company ID**: `c_organic`
- **Company Name**: `GreenLeaf Organics`
- **Company Password**: `green@123`
- **Category**: `Grocery & Staples`
- **Admin**:
  - **Email**: `admin@greenleaf.in`
  - **Password**: `admin@123`
- **Employee**:
  - **Name**: `Ramesh Packer`
  - **Email**: `packer@greenleaf.in`
  - **Role**: `Picker`

### Mock Company 2: TechTronics Hub
- **Company ID**: `c_techtronics`
- **Company Name**: `TechTronics Hub`
- **Company Password**: `tech@123`
- **Category**: `Electronics & Gadgets`
- **Admin**:
  - **Email**: `admin@techtronics.in`
  - **Password**: `admin@123`

### Mock Shopper:
- **Name**: `Asha Shopper`
- **Mobile**: `9876543210`
- **Saved Address**: `12 Market Street, Ahmedabad (Pincode: 380001)`

---

## 6. Cloud Infrastructure & Storage Buckets

### Firebase UAT Config (`UatFirebaseOptions`):
- **Project ID**: `myshop-8bd4d`
- **Web App ID**: `1:563228964842:web:a9253391747f19ae242493`
- **Android App ID**: `1:563228964842:android:5816550a1c49bdd7242493`
- **iOS App ID**: `1:563228964842:ios:546d61b0934c524a242493`
- **Auth Domain**: `myshop-8bd4d.firebaseapp.com`
- **RTDB URL**: `https://myshop-8bd4d-default-rtdb.firebaseio.com`
- **Cloud Storage**: `myshop-8bd4d.firebasestorage.app`

### Supabase Storage (Object Storage for Images):
- **Project URL**: `https://ulroxhcngufjxcjasqhd.supabase.co`
- **Anon / Public Key**: `sb_publishable_HFhZOKjVi03mMMNtNhbozA_KNo2xhPy`
- **UAT Buckets**:
  - `uat_products`: Product images (limit: 3 MB)
  - `uat_categories`: Category icons & images (limit: 3 MB)
  - `uat_banners`: Store and promotional banners (limit: 5 MB)
  - `uat_shop`: Shop logos and storefront photos (limit: 5 MB)

---

## 7. Step-by-Step Login Instructions

### Admin Login Flow (2-Step Process)

1. Open the application (by default it opens on the **Shopper Home**).
2. Tap the bottom navigation **Account** tab (`/account`).
3. Under the **Switch Mode** / App Mode card, select **Administrator** or **Employee**.
   *(Or navigate directly to `/role` or `/admin-login`)*.
4. On the **Admin Login Screen** (`/admin-login`):
   - **Step 1: Tenant Authentication**
     - **Company Name**: Enter `Masala Mart` (or `Coffee House`).
     - **Company Password**: Enter `Ayushpatel@112428@` (for Masala Mart) or `Ayush@112428@` (for Coffee House).
     - Tap **Next**.
   - **Step 2: Admin Sign-In**
     - **Admin Email**: Enter `ayushpatel112428@gmail.com` (or `work.ayushkumar112428@gmail.com`).
     - **Password**: Enter `Ayushpatel@112428@` (or `Ayush@112428@`).
     - Tap **Sign In**.
5. You are redirected to the **Admin Dashboard** (`/admin/dashboard`) managing your designated shop.

### Employee Login Flow

1. From the Role Selection screen (`/role`) or Account screen, tap **Employee Login** (`/employee-login`).
2. Enter:
   - **Company Name**: e.g. `Woodnest Living` or `Electronics`
   - **Employee Email**: e.g. `testpacker123@yopmail.com`
   - **Employee Password**: enter employee password
3. Tap **Sign In** to access the Employee Packing & Order Queue screens.

### Switching Roles from Inside the App

- **Shopper to Admin**: Account Screen → App Mode Card → Choose Admin → Enter credentials.
- **Admin to Shopper**: Admin AppBar top-right profile avatar → "Switch to Shopper" (or Account → Switch Mode → Customer).
- **Return to Admin**: A persistent Floating Action Button ("Back to Admin") is shown for quick toggling when an admin is visiting the storefront.

### Registering a New Company

To provision a fresh store in UAT:
1. Navigate to `/company-onboarding` (accessible from the link at the bottom of the Admin Login screen).
2. **Step 1**: Enter Company Name, Category, Subtitle, and Physical Address.
3. **Step 2**: Configure weekly operating hours, delivery types, minimum order amount, and set the **Company Password**.
4. **Step 3**: Upload/provide Company Logo, Banner, and Storefront image URLs, then create the **First Admin Account** (Name, Email, Mobile, Password).
5. Tap **Save** to create the store in Firestore, Realtime Database, and Firebase Authentication.
