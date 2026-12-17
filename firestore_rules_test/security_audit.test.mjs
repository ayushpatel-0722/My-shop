import { initializeTestEnvironment, assertSucceeds, assertFails } from '@firebase/rules-unit-testing';
import { doc, setDoc, updateDoc, getDoc, deleteDoc } from 'firebase/firestore';
import fs from 'fs';
import path from 'path';
import { fileURLToPath } from 'url';

const here = path.dirname(fileURLToPath(import.meta.url));
const rules = fs.readFileSync(path.join(here, '../firestore.rules'), 'utf8');
const env = await initializeTestEnvironment({
  projectId: 'demo-rules',
  firestore: { rules, host: '127.0.0.1', port: 8085 },
});

const compA = 'comp_a';
const compB = 'comp_b';

await env.withSecurityRulesDisabled(async (ctx) => {
  const db = ctx.firestore();
  await setDoc(doc(db, `companies/${compA}`), { name: 'Shop A', ownerUid: 'admin_a' });
  await setDoc(doc(db, `companies/${compB}`), { name: 'Shop B', ownerUid: 'admin_b' });
  await setDoc(doc(db, `companies/${compA}/secrets/credentials`), { companyPasswordHash: 'pbkdf2-sha256$10000$abc$def' });
  await setDoc(doc(db, `companies/${compA}/admins/admin_a`), { id: 'admin_a', companyId: compA, name: 'Admin A', email: 'a@shop.com' });
  await setDoc(doc(db, `companies/${compB}/admins/admin_b`), { id: 'admin_b', companyId: compB, name: 'Admin B', email: 'b@shop.com' });
  await setDoc(doc(db, `companies/${compA}/employees/emp_a`), { id: 'emp_a', companyId: compA, permissions: { canPack: true } });
  await setDoc(doc(db, `companies/${compB}/employees/emp_b`), { id: 'emp_b', companyId: compB, permissions: { canPack: true } });

  await setDoc(doc(db, 'users/cust_a'), { id: 'cust_a', name: 'Customer A', mobileNumber: '9876543210', role: 'customer' });
  await setDoc(doc(db, 'users/cust_b'), { id: 'cust_b', name: 'Customer B', mobileNumber: '9123456789', role: 'customer' });

  await setDoc(doc(db, `companies/${compA}/orders/ord_a`), {
    userId: 'cust_a',
    companyId: compA,
    orderStatus: 'pending',
    paymentStatus: 'pending',
    totalAmount: 500,
    subtotal: 500,
  });
  await setDoc(doc(db, `companies/${compA}/orders/ord_a/items/item_1`), {
    productId: 'p1',
    qty: 2,
    unitPrice: 250,
  });
  await setDoc(doc(db, `companies/${compB}/orders/ord_b`), {
    userId: 'cust_b',
    companyId: compB,
    orderStatus: 'pending',
    paymentStatus: 'pending',
    totalAmount: 300,
    subtotal: 300,
  });
  await setDoc(doc(db, 'orders/legacy_ord_a'), {
    userId: 'cust_a',
    companyId: compA,
    orderStatus: 'pending',
    paymentStatus: 'pending',
    totalAmount: 100,
  });
  await setDoc(doc(db, 'notifications/notif_a'), {
    recipientId: 'cust_a',
    companyId: compA,
    isRead: false,
  });
});

const unauth = () => env.unauthenticatedContext().firestore();
const as = (uid, claims = {}) => env.authenticatedContext(uid, claims).firestore();

const results = [];
async function check(name, promise, expectOk) {
  try {
    if (expectOk) await assertSucceeds(promise);
    else await assertFails(promise);
    results.push(['PASS', name]);
  } catch (e) {
    results.push(['FAIL', name, String(e.message).slice(0, 140)]);
  }
}

// 1. Profile PII protection
await check('Unauthenticated reads customer profile DENIED', getDoc(doc(unauth(), 'users/cust_a')), false);
await check('Customer A reads Customer B profile DENIED', getDoc(doc(as('cust_a'), 'users/cust_b')), false);
await check('Customer A reads own profile ALLOW', getDoc(doc(as('cust_a'), 'users/cust_a')), true);
await check('Customer A updates Customer B profile DENIED', updateDoc(doc(as('cust_a'), 'users/cust_b'), { name: 'Hacked' }), false);
await check('Customer A promotes self to admin in profile DENIED', updateDoc(doc(as('cust_a'), 'users/cust_a'), { role: 'admin' }), false);

// 2. Admin privilege escalation & secrets
await check('Customer A creates admin doc in Company A DENIED', setDoc(doc(as('cust_a'), `companies/${compA}/admins/cust_a`), { id: 'cust_a', companyId: compA }), false);
await check('Customer A reads Company A secrets DENIED', getDoc(doc(as('cust_a'), `companies/${compA}/secrets/credentials`)), false);
await check('Customer A reads Company A admin list DENIED', getDoc(doc(as('cust_a'), `companies/${compA}/admins/admin_a`)), false);

// 3. Cross-tenant isolation (claims & company docs)
await check('Company A Admin (with claim) accesses Company B orders DENIED', getDoc(doc(as('admin_a', { role: 'admin', companyId: compA }), `companies/${compB}/orders/ord_b`)), false);
await check('Company A Admin (with claim) edits Company B product DENIED', setDoc(doc(as('admin_a', { role: 'admin', companyId: compA }), `companies/${compB}/products/p_evil`), { name: 'Evil', price: 1 }), false);
await check('Company A Employee (with claim) reads Company B order DENIED', getDoc(doc(as('emp_a', { role: 'employee', companyId: compA }), `companies/${compB}/orders/ord_b`)), false);
await check('Company A Admin manages own company product ALLOW', setDoc(doc(as('admin_a', { role: 'admin', companyId: compA }), `companies/${compA}/products/p_ok`), { name: 'Good', price: 50 }), true);

// 4. Orders, items, notifications, legacy rules
await check('Customer B reads Customer A order DENIED', getDoc(doc(as('cust_b'), `companies/${compA}/orders/ord_a`)), false);
await check('Customer A reads own order ALLOW', getDoc(doc(as('cust_a'), `companies/${compA}/orders/ord_a`)), true);
await check('Customer A reads own order item ALLOW', getDoc(doc(as('cust_a'), `companies/${compA}/orders/ord_a/items/item_1`)), true);
await check('Customer A modifies order item DENIED', updateDoc(doc(as('cust_a'), `companies/${compA}/orders/ord_a/items/item_1`), { unitPrice: 1 }), false);
await check('Customer A modifies order price DENIED', updateDoc(doc(as('cust_a'), `companies/${compA}/orders/ord_a`), { totalAmount: 1 }), false);
await check('Customer A modifies payment status DENIED', updateDoc(doc(as('cust_a'), `companies/${compA}/orders/ord_a`), { paymentStatus: 'done' }), false);
await check('Customer B reads Customer A notification DENIED', getDoc(doc(as('cust_b'), 'notifications/notif_a')), false);
await check('Customer A marks own notification read ALLOW', updateDoc(doc(as('cust_a'), 'notifications/notif_a'), { isRead: true }), true);
await check('Customer A overwrites media_links DENIED', setDoc(doc(as('cust_a'), 'media_links/m1'), { imageUrl: 'https://evil.com/x.png' }), false);

await env.cleanup();
for (const r of results) console.log(r.join(' | '));
if (results.some((r) => r[0] === 'FAIL')) process.exit(1);
