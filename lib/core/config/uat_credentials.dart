/// Centralized catalog of UAT (User Acceptance Testing) company and user
/// credentials for the My-Shop application.
///
/// Use this file for reference, local development, automated testing, or
/// quick debug sign-in helpers.
class UatCredentials {
  UatCredentials._();

  // ── Firebase & Cloud Infrastructure ─────────────────────────────────────────

  static const String firebaseProjectId = 'myshop-8bd4d';
  static const String firebaseAuthDomain = 'myshop-8bd4d.firebaseapp.com';
  static const String firebaseRtdbUrl =
      'https://myshop-8bd4d-default-rtdb.firebaseio.com';
  static const String supabaseUrl = 'https://ulroxhcngufjxcjasqhd.supabase.co';
  static const String webAppUrl = 'https://myshop-8bd4d.web.app';

  // ── 1. Masala Mart (Active Live Store) ───────────────────────────────────────

  static const masalaMart = CompanyCredentials(
    companyId: 'masala-mart',
    companyName: 'Masala Mart',
    slug: 'masala-mart',
    category: 'Grocery / Spices & Cooking Ingredients',
    companyPassword: r'Ayushpatel@112428@',
    address: 'Plot 42, Spices Market, Ring Road, Unjha, Gujarat 384170, India',
    minOrderAmount: 600.0,
    admins: [
      AccountCredentials(
        name: 'Ayush Patel',
        email: 'ayushpatel112428@gmail.com',
        password: r'Ayushpatel@112428@',
        mobileNumber: '9876543210',
        role: 'admin',
      ),
    ],
  );

  // ── 2. Coffee House (Active Live Store) ──────────────────────────────────────

  static const coffeeHouse = CompanyCredentials(
    companyId: 'coffee-house-shop',
    companyName: 'Coffee House',
    slug: 'coffee-house',
    category: 'Coffee & Beverages',
    companyPassword: r'Ayush@112428@',
    address: '101 Coffee Street, Ahmedabad, Gujarat 380015, India',
    minOrderAmount: 200.0,
    admins: [
      AccountCredentials(
        name: 'Ayush Kumar',
        email: 'work.ayushkumar112428@gmail.com',
        password: r'Ayush@112428@',
        mobileNumber: '9876543210',
        role: 'admin',
      ),
      AccountCredentials(
        name: 'Mayur Patel',
        email: 'mayurpatel07@gmail.com',
        password: r'Mayur@07@',
        mobileNumber: '9825012345',
        role: 'admin',
      ),
    ],
  );

  // ── 3. Woodnest Living (Active Store) ────────────────────────────────────────

  static const woodnestLiving = CompanyCredentials(
    companyId: 'hvMiv18Ye5rzhm5ADmHu',
    companyName: 'Woodnest Living',
    slug: 'woodnest-living',
    category: 'Furniture and Home Decor',
    companyPassword: 'secret-pass',
    address:
        'Plot 24, Furniture Market, Ashram Road, Ahmedabad, Gujarat 380009',
    minOrderAmount: 2000.0,
    admins: [
      AccountCredentials(
        name: 'Ayush Kumar',
        email: 'ayushpatel.072203@gmail.com',
        role: 'admin',
      ),
      AccountCredentials(
        name: 'Ayush',
        email: 'ayushpatel112428@yopmail.com',
        role: 'admin',
      ),
    ],
    employees: [
      AccountCredentials(
        name: 'Pooja Packer',
        email: 'testpacker123@yopmail.com',
        role: 'Picker',
      ),
      AccountCredentials(
        name: 'Dev Dispatcher',
        email: 'testdispatch123@yopmail.com',
        role: 'Dispatcher',
      ),
      AccountCredentials(
        name: 'Mayur',
        email: 'mayur123@yopmail.com',
        role: 'Manager',
      ),
      AccountCredentials(
        name: 'Cash Cashier',
        email: 'testcashier123@yopmail.com',
        role: 'Cashier',
      ),
      AccountCredentials(
        name: 'Employee 01',
        email: 'testemp123@yopmail.com',
        role: 'Picker',
      ),
    ],
  );

  // ── 4. Electronics ──────────────────────────────────────────────────────────

  static const electronics = CompanyCredentials(
    companyId: '23b6f397-72ce-4d4b-8b45-00b84baec7c9',
    companyName: 'Electronics',
    slug: 'electronics',
    category: 'Electronics & Gadgets',
    companyPassword: 'ELE@121',
    admins: [
      AccountCredentials(
        name: 'Electronics Admin',
        email: 'el2468@yopmail.com',
        password: 'el@2468',
        role: 'admin',
      ),
    ],
    employees: [
      AccountCredentials(
        name: 'Raj Joshi',
        email: 'raj121@yopmail.com',
        role: 'Manager',
      ),
    ],
  );

  // ── 5. In-Memory Mock Companies (Mock Data Mode) ────────────────────────────

  static const greenLeafOrganics = CompanyCredentials(
    companyId: 'c_organic',
    companyName: 'GreenLeaf Organics',
    slug: 'greenleaf-organics',
    category: 'Grocery & Staples',
    companyPassword: 'green@123',
    admins: [
      AccountCredentials(
        name: 'Admin GreenLeaf',
        email: 'admin@greenleaf.in',
        password: 'admin@123',
        role: 'admin',
      ),
    ],
    employees: [
      AccountCredentials(
        name: 'Ramesh Packer',
        email: 'packer@greenleaf.in',
        role: 'Picker',
      ),
    ],
  );

  static const techTronicsMock = CompanyCredentials(
    companyId: 'c_techtronics',
    companyName: 'TechTronics Hub',
    slug: 'techtronics-hub',
    category: 'Electronics & Gadgets',
    companyPassword: 'tech@123',
    admins: [
      AccountCredentials(
        name: 'Admin TechTronics',
        email: 'admin@techtronics.in',
        password: 'admin@123',
        role: 'admin',
      ),
    ],
  );

  // ── 6. Test Shopper Accounts ────────────────────────────────────────────────

  static const shopperRohan = AccountCredentials(
    name: 'Rohan Buyer',
    email: 'woodnest.buyer01@yopmail.com',
    mobileNumber: '9898012345',
    role: 'user',
  );

  static const shopperAsha = AccountCredentials(
    name: 'Asha Shopper',
    mobileNumber: '9876543210',
    role: 'user',
  );
}

/// Representation of a company credential bundle for testing and development.
class CompanyCredentials {
  final String companyId;
  final String companyName;
  final String slug;
  final String category;
  final String companyPassword;
  final String address;
  final double minOrderAmount;
  final List<AccountCredentials> admins;
  final List<AccountCredentials> employees;

  const CompanyCredentials({
    required this.companyId,
    required this.companyName,
    required this.slug,
    required this.category,
    required this.companyPassword,
    this.address = '',
    this.minOrderAmount = 0.0,
    this.admins = const [],
    this.employees = const [],
  });
}

/// Representation of a user or employee credential bundle.
class AccountCredentials {
  final String name;
  final String email;
  final String password;
  final String mobileNumber;
  final String role;

  const AccountCredentials({
    required this.name,
    this.email = '',
    this.password = '',
    this.mobileNumber = '',
    required this.role,
  });
}
