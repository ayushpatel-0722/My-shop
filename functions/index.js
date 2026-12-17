const crypto = require('crypto');
const functions = require('firebase-functions');
const admin = require('firebase-admin');
const {
  limitsForCompany,
  categoryLimitForCompany,
  enforce,
  enforceCategory,
} = require('./product_limits');
const {
  roundMoney,
  effectiveUnitPriceForQty,
  quoteDeliveryFee,
  computeVoucherDiscount,
} = require('./order_pricing');

admin.initializeApp();
const db = admin.firestore();

const PBKDF2_ITERATIONS = 600000;
const RATE_LIMIT_MAX_ATTEMPTS = 5;
const RATE_LIMIT_BASE_COOLDOWN_MS = 60 * 1000;
const RATE_LIMIT_MAX_COOLDOWN_MS = 15 * 60 * 1000;

function hashCompanyPassword(password, iterations = PBKDF2_ITERATIONS) {
  const salt = crypto.randomBytes(16);
  const derived = crypto.pbkdf2Sync(String(password).trim(), salt, iterations, 32, 'sha256');
  return `pbkdf2-sha256$${iterations}$${salt.toString('base64')}$${derived.toString('base64')}`;
}

function needsHashUpgrade(stored) {
  const trimmed = String(stored || '').trim();
  if (!trimmed) return false;
  if (!trimmed.startsWith('pbkdf2-sha256$')) return true;
  const parts = trimmed.split('$');
  const iterations = parseInt(parts[1], 10);
  return !iterations || iterations < PBKDF2_ITERATIONS;
}

function verifyCompanyPasswordHash(entered, stored) {
  const trimmed = String(stored || '').trim();
  if (!trimmed) return false;
  if (!trimmed.startsWith('pbkdf2-sha256$')) {
    const a = Buffer.from(String(entered || '').trim(), 'utf8');
    const b = Buffer.from(trimmed, 'utf8');
    return a.length === b.length && crypto.timingSafeEqual(a, b);
  }
  const parts = trimmed.split('$');
  if (parts.length !== 4) return false;
  const iterations = parseInt(parts[1], 10);
  if (!iterations || iterations < 1) return false;
  try {
    const salt = Buffer.from(parts[2], 'base64');
    const expected = Buffer.from(parts[3], 'base64');
    const actual = crypto.pbkdf2Sync(String(entered || '').trim(), salt, iterations, expected.length, 'sha256');
    return actual.length === expected.length && crypto.timingSafeEqual(actual, expected);
  } catch (_) {
    return false;
  }
}

async function assertNotRateLimited(bucketKey) {
  const ref = db.collection('_rate_limits').doc(bucketKey);
  const now = Date.now();
  await db.runTransaction(async (tx) => {
    const snap = await tx.get(ref);
    if (!snap.exists) return;
    const data = snap.data() || {};
    const blockedUntil = Number(data.blockedUntilMs) || 0;
    if (blockedUntil > now) {
      const waitSec = Math.ceil((blockedUntil - now) / 1000);
      throw new functions.https.HttpsError(
        'resource-exhausted',
        `Too many failed attempts. Please wait ${waitSec}s and try again.`,
      );
    }
  });
}

async function recordRateLimitResult(bucketKey, success) {
  const ref = db.collection('_rate_limits').doc(bucketKey);
  const now = Date.now();
  await db.runTransaction(async (tx) => {
    if (success) {
      tx.delete(ref);
      return;
    }
    const snap = await tx.get(ref);
    const data = snap.exists ? (snap.data() || {}) : {};
    const failures = (Number(data.failures) || 0) + 1;
    const lockouts = Number(data.lockouts) || 0;
    if (failures >= RATE_LIMIT_MAX_ATTEMPTS) {
      const nextLockouts = lockouts + 1;
      const cooldown = Math.min(
        RATE_LIMIT_MAX_COOLDOWN_MS,
        RATE_LIMIT_BASE_COOLDOWN_MS * Math.pow(2, nextLockouts - 1),
      );
      tx.set(ref, {
        failures: 0,
        lockouts: nextLockouts,
        blockedUntilMs: now + cooldown,
        updatedAt: admin.firestore.FieldValue.serverTimestamp(),
      });
    } else {
      tx.set(ref, {
        failures,
        lockouts,
        blockedUntilMs: 0,
        updatedAt: admin.firestore.FieldValue.serverTimestamp(),
      });
    }
  });
}

async function isCallerAuthorizedCompanyAdmin(caller, companyId) {
  if (!caller || !caller.uid) return false;
  if (caller.token && caller.token.isPlatformAdmin === true) return true;
  const tokenRole = (caller.token && caller.token.role) || '';
  const tokenCompanyId = (caller.token && caller.token.companyId) || '';
  if (companyId) {
    if (tokenRole === 'admin' && tokenCompanyId === companyId) return true;
    const subAdmin = await db.collection('companies').doc(companyId).collection('admins').doc(caller.uid).get();
    if (subAdmin.exists) return true;
    const rootAdmin = await db.collection('admins').doc(caller.uid).get();
    if (rootAdmin.exists && (rootAdmin.data() || {}).companyId === companyId) return true;
    return false;
  }
  if (tokenRole === 'admin' && tokenCompanyId) return true;
  const rootAdmin = await db.collection('admins').doc(caller.uid).get();
  if (rootAdmin.exists) return true;
  const groupSnap = await db.collectionGroup('admins').where('id', '==', caller.uid).limit(1).get();
  return !groupSnap.empty;
}

const ORDER_CHAIN = [
  'pending',
  'confirmed',
  'packing',
  'ready',
  'on_the_way',
  'completed',
];

// ---------------------------------------------------------------------------
// 1. Custom claims — set role + companyId on the Firebase Auth token.
// ---------------------------------------------------------------------------
exports.setCustomClaims = functions.firestore
  .document('admins/{uid}')
  .onCreate(async (snap) => {
    const data = snap.data();
    await admin.auth().setCustomUserClaims(snap.id, {
      role: 'admin',
      companyId: data.companyId || '',
    });
  });

exports.setEmployeeClaims = functions.firestore
  .document('employees/{uid}')
  .onCreate(async (snap) => {
    const data = snap.data();
    await admin.auth().setCustomUserClaims(snap.id, {
      role: 'employee',
      companyId: data.companyId || '',
    });
  });

exports.setSubcollectionAdminClaims = functions.firestore
  .document('companies/{companyId}/admins/{uid}')
  .onCreate(async (snap, context) => {
    await admin.auth().setCustomUserClaims(context.params.uid, {
      role: 'admin',
      companyId: context.params.companyId || '',
    });
  });

exports.setSubcollectionEmployeeClaims = functions.firestore
  .document('companies/{companyId}/employees/{uid}')
  .onCreate(async (snap, context) => {
    await admin.auth().setCustomUserClaims(context.params.uid, {
      role: 'employee',
      companyId: context.params.companyId || '',
    });
  });

exports.onCompanyAdminDeleted = functions.firestore
  .document('companies/{companyId}/admins/{uid}')
  .onDelete(async (snap, context) => {
    await admin.auth().setCustomUserClaims(context.params.uid, {
      role: 'user',
      companyId: '',
    }).catch(() => {});
    return null;
  });

exports.onCompanyEmployeeDeleted = functions.firestore
  .document('companies/{companyId}/employees/{uid}')
  .onDelete(async (snap, context) => {
    await admin.auth().setCustomUserClaims(context.params.uid, {
      role: 'user',
      companyId: '',
    }).catch(() => {});
    return null;
  });

exports.setUserClaims = functions.firestore
  .document('users/{uid}')
  .onCreate(async (snap) => {
    const data = snap.data() || {};
    if (data.role && data.role !== 'customer' && data.role !== 'user') return null;
    await admin.auth().setCustomUserClaims(snap.id, {
      role: 'user',
      companyId: '',
    });
    return null;
  });

// ---------------------------------------------------------------------------
// 2. Order state machine — validate transitions + fan out notifications.
// ---------------------------------------------------------------------------
const STATUS_MESSAGES = {
  confirmed: "Your order has been confirmed.",
  cancelled: "Your order was cancelled.",
  packing: "Your order is being packed.",
  ready: "Your order is ready for pickup.",
  on_the_way: "Your order is on the way.",
  completed: "Your order has been completed.",
};

async function handleOrderUpdateLogic(before, after, orderId, orderRef, companyId) {
  const prev = before.orderStatus;
  const next = after.orderStatus;
  if (!prev || prev === next) return null;

  const prevIdx = ORDER_CHAIN.indexOf(prev);
  const nextIdx = ORDER_CHAIN.indexOf(next);
  const isForward = nextIdx === prevIdx + 1;
  const isCancel = next === 'cancelled';
  if (!isForward && !isCancel) {
    await orderRef.update({ orderStatus: prev });
    return null;
  }

  const notifCol = companyId
    ? db.collection('companies').doc(companyId).collection('notifications')
    : db.collection('notifications');

  await notifCol.add({
    recipientId: after.userId,
    companyId: companyId || after.companyId || '',
    role: 'user',
    type: 'order_status',
    title: `Order ${after.id || orderId}`,
    body: STATUS_MESSAGES[next] || `Order status: ${next}`,
    deepLink: `ecommerce://order/${orderId}`,
    isRead: false,
    createdAt: new Date().toISOString(),
  });

  if (after.userId) {
    const userSnap = await db.collection('users').doc(after.userId).get();
    const tokens = (userSnap.data() && userSnap.data().fcmTokens) || [];
    if (tokens.length) {
      await admin.messaging().sendEachForMulticast({
        tokens,
        notification: {
          title: 'Order update',
          body: STATUS_MESSAGES[next] || `Order status: ${next}`,
        },
        data: { deepLink: `ecommerce://order/${orderId}` },
      });
    }
  }

  if (before.paymentStatus !== after.paymentStatus && after.paymentStatus === 'done') {
    await notifCol.add({
      recipientId: after.userId,
      companyId: companyId || after.companyId || '',
      role: 'user',
      type: 'order_status',
      title: 'Payment received',
      body: 'We have received your payment.',
      deepLink: `ecommerce://order/${orderId}`,
      isRead: false,
      createdAt: new Date().toISOString(),
    });
  }

  return null;
}

exports.onCompanyOrderUpdate = functions.firestore
  .document('companies/{companyId}/orders/{orderId}')
  .onUpdate(async (change, context) => {
    return handleOrderUpdateLogic(
      change.before.data(),
      change.after.data(),
      context.params.orderId,
      change.after.ref,
      context.params.companyId,
    );
  });

exports.onOrderUpdate = functions.firestore
  .document('orders/{orderId}')
  .onUpdate(async (change) => {
    const after = change.after.data();
    return handleOrderUpdateLogic(
      change.before.data(),
      after,
      change.after.id,
      change.after.ref,
      after.companyId || '',
    );
  });

exports.onCompanyOrderCreated = functions.firestore
  .document('companies/{companyId}/orders/{orderId}')
  .onCreate(async (snap, context) => {
    const data = snap.data();
    const companyId = context.params.companyId || data.companyId;
    if (companyId) {
      await admin.messaging().send({
        topic: `company_${companyId}`,
        notification: {
          title: 'New order placed',
          body: `New order from ${data.companyName || 'a customer'}`,
        },
        data: { orderId: snap.id, companyId },
      });
    }
    return null;
  });

exports.onOrderCreated = functions.firestore
  .document('orders/{orderId}')
  .onCreate(async (snap) => {
    const data = snap.data();
    if (data.companyId) {
      await admin.messaging().send({
        topic: `company_${data.companyId}`,
        notification: {
          title: 'New order placed',
          body: `New order from ${data.companyName || 'a customer'}`,
        },
        data: { orderId: snap.id },
      });
    }
    return null;
  });

// ---------------------------------------------------------------------------
// 4. Stock alert — warn Admins when a product drops below threshold.
// ---------------------------------------------------------------------------
exports.onProductLowStock = functions.firestore
  .document('products/{productId}')
  .onUpdate(async (change) => {
    const after = change.after.data();
    if (after && after.stockQty != null && after.stockQty < 20) {
      const admins = await db
        .collection('admins')
        .where('companyId', '==', after.companyId || '')
        .get();
      admins.forEach((doc) => {
        db.collection('notifications').add({
          recipientId: doc.id,
          role: 'admin',
          type: 'stock_alert',
          title: 'Low stock',
          body: `${after.name || 'A product'} is low on stock (${after.stockQty} left).`,
          deepLink: '',
          isRead: false,
          createdAt: new Date().toISOString(),
        });
      });
    }
    return null;
  });

// ---------------------------------------------------------------------------
// 5. Account provisioning via Admin SDK (callable).
// ---------------------------------------------------------------------------
exports.createAdminUser = functions.https.onCall(async (data, context) => {
  const caller = context.auth;
  if (!caller || !caller.token) {
    throw new functions.https.HttpsError('unauthenticated', 'Authentication required.');
  }
  const isPlatformAdmin = caller.token.isPlatformAdmin === true;
  if (!isPlatformAdmin && caller.token.role !== 'admin') {
    throw new functions.https.HttpsError('permission-denied', 'Only admins may create admin accounts.');
  }
  const { email, password, name, mobileNumber, address, companyId } = data || {};
  const callerCompanyId = String(caller.token.companyId || '').trim();
  const companyRef = String(companyId || callerCompanyId).trim();
  if (!companyRef) {
    throw new functions.https.HttpsError('invalid-argument', 'Company ID is required.');
  }
  if (!isPlatformAdmin) {
    if (!callerCompanyId || companyRef !== callerCompanyId) {
      throw new functions.https.HttpsError('permission-denied', 'Cannot create admins for another company.');
    }
    const authorized = await isCallerAuthorizedCompanyAdmin(caller, companyRef);
    if (!authorized) {
      throw new functions.https.HttpsError('permission-denied', 'Caller is not an active admin of this company.');
    }
  }
  const companySnap = await db.collection('companies').doc(companyRef).get();
  if (!companySnap.exists) {
    throw new functions.https.HttpsError('not-found', 'Target company does not exist.');
  }
  if (!email || !password || !name) {
    throw new functions.https.HttpsError('invalid-argument', 'Name, email, and password are required.');
  }
  const user = await admin.auth().createUser({ email: String(email).trim(), password: String(password) });
  await admin.auth().setCustomUserClaims(user.uid, { role: 'admin', companyId: companyRef });
  const adminDoc = {
    id: user.uid,
    companyId: companyRef,
    name: String(name).trim(),
    email: String(email).trim(),
    mobileNumber: mobileNumber || '',
    address: address || '',
    gender: 'other',
    createdBy: caller.uid,
    emailVerified: false,
  };
  await db.collection('companies').doc(companyRef).collection('admins').doc(user.uid).set(adminDoc);
  return { uid: user.uid };
});

exports.createEmployeeUser = functions.https.onCall(async (data, context) => {
  const caller = context.auth;
  if (!caller || !caller.token) {
    throw new functions.https.HttpsError('unauthenticated', 'Authentication required.');
  }
  const isPlatformAdmin = caller.token.isPlatformAdmin === true;
  if (!isPlatformAdmin && caller.token.role !== 'admin') {
    throw new functions.https.HttpsError('permission-denied', 'Only admins may create employee accounts.');
  }
  const { email, password, name, role, permissions, companyId } = data || {};
  const callerCompanyId = String(caller.token.companyId || '').trim();
  const companyRef = String(companyId || callerCompanyId).trim();
  if (!companyRef) {
    throw new functions.https.HttpsError('invalid-argument', 'Company ID is required.');
  }
  if (!isPlatformAdmin) {
    if (!callerCompanyId || companyRef !== callerCompanyId) {
      throw new functions.https.HttpsError('permission-denied', 'Cannot create employees for another company.');
    }
    const authorized = await isCallerAuthorizedCompanyAdmin(caller, companyRef);
    if (!authorized) {
      throw new functions.https.HttpsError('permission-denied', 'Caller is not an active admin of this company.');
    }
  }
  const companySnap = await db.collection('companies').doc(companyRef).get();
  if (!companySnap.exists) {
    throw new functions.https.HttpsError('not-found', 'Target company does not exist.');
  }
  if (!email || !password || !name) {
    throw new functions.https.HttpsError('invalid-argument', 'Name, email, and password are required.');
  }
  const rawPerms = (permissions && typeof permissions === 'object') ? permissions : {};
  const sanitizedPerms = {
    canPack: rawPerms.canPack !== false,
    canDispatch: rawPerms.canDispatch === true,
    canManageOrders: rawPerms.canManageOrders === true,
  };
  const user = await admin.auth().createUser({ email: String(email).trim(), password: String(password) });
  await admin.auth().setCustomUserClaims(user.uid, { role: 'employee', companyId: companyRef });
  const empDoc = {
    id: user.uid,
    companyId: companyRef,
    name: String(name).trim(),
    email: String(email).trim(),
    role: role || 'Picker',
    details: '',
    address: '',
    dob: null,
    gender: 'other',
    permissions: sanitizedPerms,
    shiftActive: true,
    createdBy: caller.uid,
  };
  await db.collection('companies').doc(companyRef).collection('employees').doc(user.uid).set(empDoc);
  return { uid: user.uid };
});

// ---------------------------------------------------------------------------
// 6. Voucher validation — authenticated server-side check.
// ---------------------------------------------------------------------------
exports.validateVoucher = functions.https.onCall(async (data, context) => {
  if (!context.auth) {
    throw new functions.https.HttpsError('unauthenticated', 'Authentication required to validate vouchers.');
  }
  const { voucherCode, companyId, subtotal } = data || {};
  const cleanCompanyId = String(companyId || '').trim();
  const cleanCode = String(voucherCode || '').trim().replace(/\s+/g, '').toUpperCase();
  if (!cleanCompanyId || !cleanCode) {
    return { valid: false, reason: 'Invalid voucher request' };
  }

  let snap = await db
    .collection('companies')
    .doc(cleanCompanyId)
    .collection('vouchers')
    .where('code', '==', cleanCode)
    .limit(1)
    .get();
  if (snap.empty) {
    snap = await db
      .collection('vouchers')
      .where('companyId', '==', cleanCompanyId)
      .where('code', '==', cleanCode)
      .limit(1)
      .get();
  }
  if (snap.empty) {
    return { valid: false, reason: 'Invalid code' };
  }
  const v = snap.docs[0].data();
  if (v.isActive === false) {
    return { valid: false, reason: 'Voucher is disabled' };
  }
  if (v.expiryDate && new Date(v.expiryDate) < new Date()) {
    return { valid: false, reason: 'Voucher expired' };
  }
  if (v.minOrderAmt && Number(subtotal || 0) < v.minOrderAmt) {
    return { valid: false, reason: 'Minimum order amount not met' };
  }
  if ((v.usedOrderIds || []).length >= (v.maxUses || 0) && v.maxUses > 0) {
    return { valid: false, reason: 'Voucher limit reached' };
  }
  const usageByUser = (v.usageByUser && typeof v.usageByUser === 'object') ? v.usageByUser : {};
  if (v.perUserLimit > 0 && (Number(usageByUser[context.auth.uid]) || 0) >= v.perUserLimit) {
    return { valid: false, reason: 'Per-user voucher limit reached' };
  }
  return {
    valid: true,
    discountType: v.discountType,
    discountValue: v.discountValue,
    appliesTo: v.appliesTo,
    productIds: v.productIds || [],
    categoryIds: v.categoryIds || [],
    minOrderAmt: v.minOrderAmt || 0,
  };
});

async function verifyStorefrontPasswordInternal(enteredPassword) {
  const docRef = db.collection('home_screen_confing_password').doc('password');
  const snap = await docRef.get();
  if (!snap.exists) {
    return { configured: false, valid: false };
  }
  const data = snap.data() || {};
  const stored = String(data.passwordHash || data.password || '').trim();
  if (!stored) {
    return { configured: false, valid: false };
  }
  const valid = verifyCompanyPasswordHash(enteredPassword, stored);
  // Auto-migrate legacy plaintext or low-iteration hash to PBKDF2-SHA256 (600k iterations)
  if (valid && needsHashUpgrade(stored)) {
    const hash = hashCompanyPassword(enteredPassword);
    await docRef.set({
      passwordHash: hash,
      password: admin.firestore.FieldValue.delete(),
      migratedAt: admin.firestore.FieldValue.serverTimestamp(),
    }, { merge: true }).catch(() => {});
  }
  return { configured: true, valid };
}

exports.verifyStorefrontPassword = functions.https.onCall(async (data, context) => {
  if (!context.auth) {
    throw new functions.https.HttpsError('unauthenticated', 'Authentication required.');
  }
  const companyId = String((data && data.companyId) || '').trim();
  const authorized = await isCallerAuthorizedCompanyAdmin(context.auth, companyId);
  if (!authorized) {
    throw new functions.https.HttpsError('permission-denied', 'Only company admins may unlock storefront settings.');
  }

  const rateKey = `storefront_${context.auth.uid}`;
  await assertNotRateLimited(rateKey);

  const password = String((data && data.password) || '').trim();
  if (!password) {
    await recordRateLimitResult(rateKey, false);
    return { configured: true, valid: false };
  }
  const res = await verifyStorefrontPasswordInternal(password);
  if (res.configured) {
    await recordRateLimitResult(rateKey, res.valid);
  }
  return res;
});

// ---------------------------------------------------------------------------
// 7. Atomic company + initial admin provisioning (callable)
// Restricted to authenticated development/UAT environments. Production backend
// rejects company creation requests.
// ---------------------------------------------------------------------------
exports.createCompanyWithAdmin = functions.https.onCall(async (data, context) => {
  const projectId = process.env.GCLOUD_PROJECT || process.env.GCP_PROJECT || '';
  if (projectId === 'mega-basket-hub') {
    throw new functions.https.HttpsError('permission-denied', 'Company creation is disabled in production.');
  }
  if (!context.auth) {
    throw new functions.https.HttpsError('unauthenticated', 'Authentication required to create a company.');
  }

  const storefrontPassword = String((data && data.storefrontPassword) || '').trim();
  const pwCheck = await verifyStorefrontPasswordInternal(storefrontPassword);
  if (!pwCheck.configured || !pwCheck.valid) {
    throw new functions.https.HttpsError('permission-denied', 'Invalid storefront verification password.');
  }

  console.log('createCompanyWithAdmin invoked', { uid: context.auth.uid, time: new Date().toISOString() });
  const company = data && data.company;
  const adminData = data && data.admin;
  if (!company || !adminData) {
    console.error('Missing company or admin data', { data });
    throw new functions.https.HttpsError('invalid-argument', 'Missing company or admin data');
  }
  if (!company.name || !company.companyPassword) {
    throw new functions.https.HttpsError('invalid-argument', 'Company name and password required');
  }
  if (!adminData.email || !adminData.password || !adminData.name) {
    throw new functions.https.HttpsError('invalid-argument', 'Admin name, email and password required');
  }

  const companyRef = db.collection('companies').doc();
  const companyId = companyRef.id;

  try {
    let user = null;
    try {
      // Create Firebase Auth user for admin first so we know ownerUid
      console.log('Creating auth user for admin', { email: adminData.email });
      user = await admin.auth().createUser({
        email: adminData.email,
        password: adminData.password,
        displayName: adminData.name,
      });
      console.log('Auth user created', { uid: user.uid });
    } catch (createErr) {
      console.error('Error creating auth user', createErr && createErr.stack ? createErr.stack : createErr);
      if (createErr && createErr.code) {
        if (createErr.code === 'auth/email-already-exists') {
          throw new functions.https.HttpsError('already-exists', 'Email already in use');
        }
        if (createErr.code === 'auth/invalid-password') {
          throw new functions.https.HttpsError('invalid-argument', 'Invalid or weak password');
        }
      }
      throw new functions.https.HttpsError('internal', createErr.message || 'Failed to create auth user');
    }

    // Create public company doc WITHOUT plaintext companyPassword
    await companyRef.set({
      name: company.name,
      slug: company.slug || (company.name || '').toLowerCase().replace(/\s+/g, '-'),
      ownerUid: user.uid,
      details: company.details || '',
      address: company.address || '',
      logoUrl: company.logoUrl || '',
      currency: company.currency || 'INR',
      deliveryTypes: company.deliveryTypes || [],
      weeklyHours: company.weeklyHours || [],
      openingDate: new Date().toISOString(),
      status: 'active',
    });

    // Store hashed company password in server-only secrets subcollection
    await companyRef.collection('secrets').doc('credentials').set({
      companyPasswordHash: hashCompanyPassword(company.companyPassword),
      updatedAt: admin.firestore.FieldValue.serverTimestamp(),
    });

    try {
      // Create admin doc inside companies/{companyId}/admins/{uid}
      console.log('Creating admin doc for uid', user.uid);
      await companyRef.collection('admins').doc(user.uid).set({
        id: user.uid,
        companyId: companyId,
        name: adminData.name,
        email: adminData.email,
        mobileNumber: adminData.mobileNumber || '',
        address: adminData.address || '',
        gender: adminData.gender || 'other',
        createdBy: null,
        emailVerified: false,
      });

      // Set custom claims
      await admin.auth().setCustomUserClaims(user.uid, { role: 'admin', companyId });
      console.log('Custom claims set for uid', user.uid, 'companyId', companyId);

      return { companyId, uid: user.uid };
    } catch (err) {
      console.error('Error finalizing provisioning', err && err.stack ? err.stack : err);
      try {
        if (user && user.uid) await admin.auth().deleteUser(user.uid);
      } catch (delErr) {
        console.error('Failed to delete user during rollback', delErr);
      }
      await companyRef.delete().catch(() => {});
      throw new functions.https.HttpsError('internal', err.message || 'Provisioning failed');
    }
  } catch (err) {
    console.error('Unhandled error in createCompanyWithAdmin', err && err.stack ? err.stack : err);
    if (err instanceof functions.https.HttpsError) throw err;
    const msg = err && err.message ? err.message : 'Provisioning failed';
    throw new functions.https.HttpsError('internal', msg);
  }
});

// Server-side company password verification (keeps password hashes out of public reads)
exports.verifyCompanyPassword = functions.https.onCall(async (data, context) => {
  if (!context.auth) {
    throw new functions.https.HttpsError('unauthenticated', 'Authentication required');
  }
  const companyId = String((data && data.companyId) || '').trim();
  const companyPassword = String((data && data.companyPassword) || '').trim();
  if (!companyId || !companyPassword) {
    return { valid: false };
  }

  const safeCompKey = companyId.replace(/[^a-zA-Z0-9_-]/g, '_');
  const rateKey = `company_${context.auth.uid}_${safeCompKey}`;
  await assertNotRateLimited(rateKey);

  const companyRef = db.collection('companies').doc(companyId);
  const secretSnap = await companyRef.collection('secrets').doc('credentials').get();
  if (secretSnap.exists && secretSnap.data() && secretSnap.data().companyPasswordHash) {
    const storedHash = String(secretSnap.data().companyPasswordHash).trim();
    const valid = verifyCompanyPasswordHash(companyPassword, storedHash);
    if (valid && needsHashUpgrade(storedHash)) {
      await companyRef.collection('secrets').doc('credentials').set({
        companyPasswordHash: hashCompanyPassword(companyPassword),
        migratedAt: admin.firestore.FieldValue.serverTimestamp(),
      }, { merge: true }).catch(() => {});
    }
    await recordRateLimitResult(rateKey, valid);
    return { valid };
  }

  // Legacy migration fallback: check company doc and migrate hash into secrets/credentials
  const companySnap = await companyRef.get();
  if (!companySnap.exists) {
    await recordRateLimitResult(rateKey, false);
    return { valid: false };
  }
  const legacyPass = String((companySnap.data() && companySnap.data().companyPassword) || '').trim();
  if (!legacyPass) {
    await recordRateLimitResult(rateKey, false);
    return { valid: false };
  }

  const valid = verifyCompanyPasswordHash(companyPassword, legacyPass);
  if (valid) {
    const hash = needsHashUpgrade(legacyPass)
      ? hashCompanyPassword(companyPassword)
      : legacyPass;
    await companyRef.collection('secrets').doc('credentials').set({
      companyPasswordHash: hash,
      migratedAt: admin.firestore.FieldValue.serverTimestamp(),
    });
    await companyRef.update({ companyPassword: admin.firestore.FieldValue.delete() }).catch(() => {});
  }
  await recordRateLimitResult(rateKey, valid);
  return { valid };
});

// ---------------------------------------------------------------------------
// Authoritative server-side order creation (H1)
// Re-fetches product prices, variants, add-ons, stock, delivery charges, and
// vouchers from Firestore inside a transaction. Never trusts client prices.
// ---------------------------------------------------------------------------
exports.placeOrder = functions.https.onCall(async (data, context) => {
  if (!context.auth) {
    throw new functions.https.HttpsError('unauthenticated', 'Authentication required to place orders.');
  }
  const uid = context.auth.uid;
  const roleClaim = (context.auth.token && context.auth.token.role) || '';
  if (roleClaim === 'admin' || roleClaim === 'employee') {
    throw new functions.https.HttpsError('permission-denied', 'Staff accounts cannot place shopper orders.');
  }

  const rawOrders = Array.isArray(data && data.orders)
    ? data.orders
    : (data && data.companyId ? [data] : []);
  if (rawOrders.length === 0 || rawOrders.length > 10) {
    throw new functions.https.HttpsError('invalid-argument', 'Provide between 1 and 10 orders.');
  }

  const userSnap = await db.collection('users').doc(uid).get();
  const userData = userSnap.exists ? (userSnap.data() || {}) : {};
  const results = [];

  for (const reqOrder of rawOrders) {
    const companyId = String((reqOrder && reqOrder.companyId) || '').trim();
    if (!companyId) {
      throw new functions.https.HttpsError('invalid-argument', 'companyId is required.');
    }
    const reqItems = Array.isArray(reqOrder.items) ? reqOrder.items : [];
    if (reqItems.length === 0 || reqItems.length > 100) {
      throw new functions.https.HttpsError('invalid-argument', 'Each order must contain 1..100 items.');
    }

    const rawId = String((reqOrder && reqOrder.id) || '').trim();
    const safeOrderId = /^[a-zA-Z0-9_-]{4,128}$/.test(rawId) ? rawId : '';

    // Pre-fetch previous order count for firstTimeOnly vouchers (outside tx)
    const prevOrdersSnap = await db
      .collection('companies')
      .doc(companyId)
      .collection('orders')
      .where('userId', '==', uid)
      .limit(1)
      .get();
    const previousOrderCount = prevOrdersSnap.size;

    const deliveryType = reqOrder.deliveryType === 'self_pickup' ? 'self_pickup' : 'home_delivery';
    const pincode = String(reqOrder.pincode || '').trim();
    const voucherCode = String(reqOrder.voucherCode || '').trim().replace(/\s+/g, '').toUpperCase();
    const voucherId = String(reqOrder.voucherId || '').trim();

    const created = await db.runTransaction(async (tx) => {
      const ordersCol = db.collection('companies').doc(companyId).collection('orders');
      const orderRef = safeOrderId ? ordersCol.doc(safeOrderId) : ordersCol.doc();
      const orderId = orderRef.id;

      // Idempotency check
      if (safeOrderId) {
        const existingSnap = await tx.get(orderRef);
        if (existingSnap.exists) {
          const existing = existingSnap.data() || {};
          if (existing.userId !== uid) {
            throw new functions.https.HttpsError('permission-denied', 'Order ID conflict.');
          }
          const itemsSnap = await tx.get(orderRef.collection('items'));
          return {
            ...existing,
            items: itemsSnap.docs.map((d) => d.data()),
          };
        }
      }

      const companyRef = db.collection('companies').doc(companyId);
      const companySnap = await tx.get(companyRef);
      if (!companySnap.exists) {
        throw new functions.https.HttpsError('not-found', 'Store not found.');
      }
      const companyData = companySnap.data() || {};
      const isClosed = companyData.isActive === false || (companyData.status && companyData.status !== 'active');
      const planExp = companyData.planExpiresAt
        ? (companyData.planExpiresAt.toDate ? companyData.planExpiresAt.toDate() : new Date(companyData.planExpiresAt))
        : null;
      const isExpired = planExp && Number.isFinite(planExp.getTime()) && new Date() > planExp;
      if (isClosed || isExpired) {
        throw new functions.https.HttpsError('failed-precondition', 'Store is currently closed.');
      }

      // Deduplicate & read all product docs (subcollection with legacy root fallback)
      const uniqueProductIds = [...new Set(reqItems.map((i) => String((i && i.productId) || '').trim()).filter(Boolean))];
      if (uniqueProductIds.length === 0) {
        throw new functions.https.HttpsError('invalid-argument', 'Valid productId is required.');
      }
      const productSnaps = new Map();
      for (const pid of uniqueProductIds) {
        const pRef = companyRef.collection('products').doc(pid);
        let pSnap = await tx.get(pRef);
        if (!pSnap.exists) {
          const legacyRef = db.collection('products').doc(pid);
          const legacySnap = await tx.get(legacyRef);
          if (legacySnap.exists && (legacySnap.data() || {}).companyId === companyId) {
            pSnap = legacySnap;
          }
        }
        if (!pSnap.exists) {
          throw new functions.https.HttpsError('not-found', `Product ${pid} not found.`);
        }
        productSnaps.set(pid, { ref: pSnap.ref, data: pSnap.data() || {} });
      }

      // Read delivery charge doc if needed (subcollection with legacy root fallback)
      let pincodeDeliveryCharge = 0;
      if (deliveryType === 'home_delivery' && (!Array.isArray(companyData.deliverySlabs) || companyData.deliverySlabs.length === 0) && pincode) {
        const dcSnap = await tx.get(companyRef.collection('delivery_charges').doc(pincode));
        if (dcSnap.exists) {
          pincodeDeliveryCharge = Number((dcSnap.data() || {}).charge) || 0;
        } else {
          const legacyDc = await tx.get(
            db.collection('delivery_charges')
              .where('companyId', '==', companyId)
              .where('pincode', '==', pincode)
              .limit(1)
          );
          if (!legacyDc.empty) {
            pincodeDeliveryCharge = Number((legacyDc.docs[0].data() || {}).charge) || 0;
          }
        }
      }

      // Read voucher doc if provided (subcollection with legacy root fallback)
      let voucherRef = null;
      let voucherData = null;
      if (voucherId) {
        const vRef = companyRef.collection('vouchers').doc(voucherId);
        const vSnap = await tx.get(vRef);
        if (vSnap.exists) {
          voucherRef = vRef;
          voucherData = vSnap.data() || {};
        } else {
          const legacyVRef = db.collection('vouchers').doc(voucherId);
          const legacyVSnap = await tx.get(legacyVRef);
          if (legacyVSnap.exists && (legacyVSnap.data() || {}).companyId === companyId) {
            voucherRef = legacyVRef;
            voucherData = legacyVSnap.data() || {};
          }
        }
      } else if (voucherCode) {
        const vQuery = await tx.get(companyRef.collection('vouchers').where('code', '==', voucherCode).limit(1));
        if (!vQuery.empty) {
          voucherRef = vQuery.docs[0].ref;
          voucherData = vQuery.docs[0].data() || {};
        } else {
          const legacyVQuery = await tx.get(
            db.collection('vouchers')
              .where('companyId', '==', companyId)
              .where('code', '==', voucherCode)
              .limit(1)
          );
          if (!legacyVQuery.empty) {
            voucherRef = legacyVQuery.docs[0].ref;
            voucherData = legacyVQuery.docs[0].data() || {};
          }
        }
      }

      // Build authoritative order items & stock updates
      const authoritativeItems = [];
      const stockMutations = new Map(); // productId -> updated data
      let subtotal = 0;

      for (const rawItem of reqItems) {
        const pid = String((rawItem && rawItem.productId) || '').trim();
        const qty = Math.trunc(Number(rawItem && rawItem.qty) || 0);
        const variantId = String((rawItem && rawItem.variantId) || '').trim();
        const variantSku = String((rawItem && rawItem.variantSku) || '').trim();
        const variantLabel = String((rawItem && (rawItem.variantLabel || rawItem.variantTitle)) || '').trim();
        const entry = productSnaps.get(pid);
        const pData = stockMutations.get(pid) || JSON.parse(JSON.stringify(entry.data));

        if (pData.isPublished === false) {
          throw new functions.https.HttpsError('failed-precondition', `${pData.name || pid} is not available.`);
        }
        const minQty = Number(pData.minimumQuantity) > 0 ? Math.trunc(Number(pData.minimumQuantity)) : 1;
        if (qty < minQty) {
          throw new functions.https.HttpsError('invalid-argument', `${pData.name || pid} requires minimum quantity ${minQty}.`);
        }

        const variants = Array.isArray(pData.variants) ? pData.variants : [];
        let matchedVariant = null;
        let matchedVariantIdx = -1;
        if (variantId || variantSku || variantLabel) {
          matchedVariantIdx = variants.findIndex((v) =>
            (variantId && String(v.variantId || '') === variantId) ||
            (variantSku && String(v.sku || '') === variantSku) ||
            (variantLabel && String(v.label || '') === variantLabel)
          );
          if (matchedVariantIdx < 0 && variants.length > 0) {
            throw new functions.https.HttpsError('invalid-argument', `Selected variant not found for ${pData.name || pid}.`);
          }
          if (matchedVariantIdx >= 0) {
            matchedVariant = variants[matchedVariantIdx];
          }
        }

        // Verify & deduct stock
        if (matchedVariant) {
          if (matchedVariant.isUnlimitedStock !== true) {
            const avail = Math.trunc(Number(matchedVariant.stockQty) || 0);
            if (avail < qty) {
              throw new functions.https.HttpsError('failed-precondition', `Insufficient stock for ${pData.name || pid}.`);
            }
            matchedVariant.stockQty = avail - qty;
            variants[matchedVariantIdx] = matchedVariant;
            pData.variants = variants;
          }
        } else if (pData.isUnlimitedStock !== true) {
          const avail = Math.trunc(Number(pData.stockQty) || 0);
          if (avail < qty) {
            throw new functions.https.HttpsError('failed-precondition', `Insufficient stock for ${pData.name || pid}.`);
          }
          pData.stockQty = avail - qty;
        }
        stockMutations.set(pid, pData);

        // Authoritative unit price
        let unitPrice = 0;
        let mrp = 0;
        if (matchedVariant) {
          const vPrice = Number(matchedVariant.priceOverride) > 0 ? Number(matchedVariant.priceOverride) : Number(pData.price) || 0;
          const vMrp = Number(matchedVariant.mrpOverride) > 0 ? Number(matchedVariant.mrpOverride) : Number(pData.mrp) || vPrice;
          const baseProdPrice = Number(pData.price) || 0;
          const usesTiers = Array.isArray(pData.discountTiers) && pData.discountTiers.length > 0 && Math.abs(vPrice - baseProdPrice) < 0.001;
          unitPrice = usesTiers ? effectiveUnitPriceForQty(pData, qty) : roundMoney(vPrice);
          mrp = roundMoney(Math.max(unitPrice, vMrp));
        } else {
          unitPrice = effectiveUnitPriceForQty(pData, qty);
          mrp = roundMoney(Math.max(unitPrice, Number(pData.mrp) || unitPrice));
        }

        // Authoritative add-ons (matched by id or title from product.addOns)
        const catalogAddOns = Array.isArray(pData.addOns) ? pData.addOns : [];
        const requestedAddOnKeys = Array.isArray(rawItem.addOnIds)
          ? rawItem.addOnIds.map((x) => String(x || '').trim()).filter(Boolean)
          : [];
        const resolvedAddOns = [];
        let addOnUnitTotal = 0;
        for (const key of requestedAddOnKeys) {
          const found = catalogAddOns.find((a) =>
            a && a.isActive !== false &&
            (String(a.id || '') === key || String(a.title || a.name || '') === key)
          );
          if (found) {
            const rawAmt = Number(found.amount ?? found.price ?? 0);
            const rawDisc = Number(found.discountAmt ?? 0);
            const rawSelling = (rawDisc > 0 && rawDisc < rawAmt) ? rawDisc : (rawAmt > 0 ? rawAmt : Number(found.price || 0));
            const aPrice = roundMoney(Math.max(0, rawSelling));
            const aMrp = roundMoney(Math.max(aPrice, rawAmt));
            addOnUnitTotal = roundMoney(addOnUnitTotal + aPrice);
            resolvedAddOns.push({
              addOnId: String(found.id || found.title || found.name || ''),
              title: String(found.title || found.name || ''),
              price: aPrice,
              mrp: aMrp,
            });
          }
        }

        const effectiveUnitWithAddOns = roundMoney(unitPrice + addOnUnitTotal);
        const lineTotal = roundMoney(effectiveUnitWithAddOns * qty);
        subtotal = roundMoney(subtotal + lineTotal);

        const images = Array.isArray(pData.images) ? pData.images : [];
        authoritativeItems.push({
          productId: pid,
          categoryId: String(pData.categoryId || ''),
          qty,
          unitPrice: effectiveUnitWithAddOns,
          lineTotal,
          name: String(pData.name || ''),
          image: images.length > 0 ? String(images[0]) : '',
          variantTitle: matchedVariant ? String(matchedVariant.label || '') : '',
          variantSku: matchedVariant ? String(matchedVariant.sku || '') : '',
          variantLabel: matchedVariant ? String(matchedVariant.label || '') : '',
          unitValue: matchedVariant ? Number(matchedVariant.unitValue || 0) : Number(pData.unitValue || 0),
          unitType: matchedVariant ? String(matchedVariant.unitType || '') : String(pData.unitType || ''),
          mrp,
          addOns: resolvedAddOns,
        });
      }

      if (deliveryType === 'home_delivery') {
        const minOrderAmt = Number(companyData.minOrderAmount) || 0;
        if (minOrderAmt > 0 && subtotal + 0.005 < minOrderAmt) {
          throw new functions.https.HttpsError('failed-precondition', `Minimum order value for delivery is ₹${minOrderAmt}.`);
        }
      }

      let deliveryCharge = 0;
      if (deliveryType === 'home_delivery') {
        const slabs = Array.isArray(companyData.deliverySlabs) ? companyData.deliverySlabs : [];
        if (slabs.length > 0) {
          const quote = quoteDeliveryFee(slabs, reqOrder.deliveryDistanceKm);
          if (!quote.available) {
            throw new functions.https.HttpsError('failed-precondition', 'Delivery is not available at this distance.');
          }
          deliveryCharge = quote.charge;
        } else {
          deliveryCharge = roundMoney(Math.max(0, pincodeDeliveryCharge));
        }
      }

      const voucherEval = computeVoucherDiscount({
        voucher: voucherData,
        items: authoritativeItems,
        subtotal,
        deliveryCharge,
        userId: uid,
        previousOrderCount,
      });
      if (!voucherEval.valid) {
        throw new functions.https.HttpsError('failed-precondition', voucherEval.reason || 'Voucher cannot be applied.');
      }

      const discountAmount = roundMoney(voucherEval.discount || 0);
      const effectiveDeliveryCharge = roundMoney(Math.max(0, deliveryCharge - (voucherEval.deliveryDiscount || 0)));
      const totalAmount = roundMoney(Math.max(0, subtotal - discountAmount + effectiveDeliveryCharge));
      const nowIso = new Date().toISOString();

      const orderDoc = {
        id: orderId,
        userId: uid,
        customerName: String(userData.name || reqOrder.customerName || '').trim(),
        customerEmail: String(userData.email || reqOrder.customerEmail || context.auth.token.email || '').trim(),
        customerPhone: String(userData.mobileNumber || userData.phone || reqOrder.customerPhone || '').trim(),
        companyId,
        companyName: String(companyData.name || reqOrder.companyName || '').trim(),
        subtotal,
        discountAmount,
        deliveryCharge: effectiveDeliveryCharge,
        ...(reqOrder.deliveryDistanceKm != null ? { deliveryDistanceKm: Number(reqOrder.deliveryDistanceKm) } : {}),
        totalAmount,
        address: deliveryType === 'home_delivery' ? String(reqOrder.address || '').trim() : '',
        pincode: deliveryType === 'home_delivery' ? pincode : '',
        ...(deliveryType === 'self_pickup' && reqOrder.pickupShop ? { pickupShop: reqOrder.pickupShop } : {}),
        voucherId: voucherRef ? voucherRef.id : null,
        voucherCode: voucherData ? String(voucherData.code || voucherCode) : '',
        paymentMethod: String(reqOrder.paymentMethod || '').trim(),
        paymentStatus: 'pending',
        paymentVerifiedBy: null,
        paymentVerifiedAt: null,
        orderStatus: 'pending',
        deliveryType,
        employeePackingDone: false,
        statusHistory: [{ status: 'pending', note: 'Order placed', timestamp: nowIso }],
        stockRestored: false,
        createdAt: nowIso,
        updatedAt: nowIso,
      };

      // Write stock updates, voucher usage, order, and order items atomically
      for (const [pid, updatedProduct] of stockMutations.entries()) {
        const entry = productSnaps.get(pid);
        tx.update(entry.ref, {
          stockQty: updatedProduct.stockQty,
          ...(Array.isArray(updatedProduct.variants) ? { variants: updatedProduct.variants } : {}),
        });
      }

      if (voucherRef && voucherData) {
        const usedOrderIds = Array.isArray(voucherData.usedOrderIds) ? [...voucherData.usedOrderIds] : [];
        if (!usedOrderIds.includes(orderId)) usedOrderIds.push(orderId);
        const usageByUser = voucherData.usageByUser && typeof voucherData.usageByUser === 'object'
          ? { ...voucherData.usageByUser }
          : {};
        usageByUser[uid] = (Number(usageByUser[uid]) || 0) + 1;
        tx.update(voucherRef, {
          usedOrderIds,
          usageByUser,
          usageCount: usedOrderIds.length,
        });
      }

      tx.set(orderRef, orderDoc);
      for (const item of authoritativeItems) {
        const { lineTotal: _lt, categoryId: _cid, ...storedItem } = item;
        tx.set(orderRef.collection('items').doc(), storedItem);
      }

      return { ...orderDoc, items: authoritativeItems };
    });

    results.push(created);
  }

  return { orders: results };
});

// Authenticated connectivity check (L5: requires auth, avoids logging payloads)
exports.ping = functions.https.onCall(async (data, context) => {
  if (!context.auth) {
    throw new functions.https.HttpsError('unauthenticated', 'Authentication required.');
  }
  return { ok: true, time: new Date().toISOString() };
});

// ---------------------------------------------------------------------------
// Plan limits: `max_products` / `plan` on the company sets the most products
// the shop may publish; every plan allows an extra 5 unpublished products. The
// app checks first, and these Cloud Functions enforce the final limit on the
// server (protecting against modified clients or concurrent writes).
//
// Every write to a shop's products or categories runs inside a transaction that
// also writes a small per-shop lock document, serializing concurrent writes so
// they always observe each other's counts.
// ---------------------------------------------------------------------------
exports.enforceProductLimits = functions.firestore
  .document('companies/{companyId}/products/{productId}')
  .onWrite(async (change, context) => {
    if (!change.after.exists) return null; // deletions only free room
    const { companyId, productId } = context.params;

    const company = await db.collection('companies').doc(companyId).get();
    const limits = limitsForCompany(company.data());
    if (!limits) return null;

    const createdNow = !change.before.exists;
    const wasPublished =
      change.before.exists && change.before.data().isPublished !== false;
    const lockRef = db.collection('product_limit_locks').doc(companyId);
    const productsRef = db
      .collection('companies')
      .doc(companyId)
      .collection('products');

    await db.runTransaction(async (tx) => {
      await tx.get(lockRef);
      const snap = await tx.get(productsRef);
      const docs = snap.docs.map((d) => ({
        id: d.id,
        published: d.data().isPublished !== false,
      }));
      const action = enforce({
        limits,
        docs,
        productId,
        createdNow,
        wasPublished,
      });
      if (action === 'delete') {
        tx.delete(change.after.ref);
      } else if (action === 'unpublish') {
        tx.update(change.after.ref, { isPublished: false });
      }
      tx.set(
        lockRef,
        { checkedAt: admin.firestore.FieldValue.serverTimestamp() },
        { merge: true },
      );
    });
    return null;
  });

exports.enforceCategoryLimits = functions.firestore
  .document('companies/{companyId}/categories/{categoryId}')
  .onWrite(async (change, context) => {
    if (!change.after.exists) return null; // deletions only free room
    const { companyId } = context.params;

    const company = await db.collection('companies').doc(companyId).get();
    const maxCategories = categoryLimitForCompany(company.data());
    if (maxCategories == null) return null;

    const createdNow = !change.before.exists;
    if (!createdNow) return null; // edits never consume another category slot

    const lockRef = db.collection('category_limit_locks').doc(companyId);
    const categoriesRef = db
      .collection('companies')
      .doc(companyId)
      .collection('categories');

    await db.runTransaction(async (tx) => {
      await tx.get(lockRef);
      const snap = await tx.get(categoriesRef);
      const docs = snap.docs.map((d) => ({ id: d.id }));
      const action = enforceCategory({
        maxCategories,
        docs,
        createdNow,
      });
      if (action === 'delete') {
        tx.delete(change.after.ref);
      }
      tx.set(
        lockRef,
        { checkedAt: admin.firestore.FieldValue.serverTimestamp() },
        { merge: true },
      );
    });
    return null;
  });

