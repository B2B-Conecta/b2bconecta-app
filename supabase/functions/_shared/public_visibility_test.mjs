import test from 'node:test';
import assert from 'node:assert/strict';
import {
  isProductPubliclyVisible,
  isSupplierPubliclyActive,
  publicSupplierDisplayName,
  publicSupplierLogoPath,
  PLATFORM_BRAND,
} from './public_visibility.mjs';

const supplier = (extra = {}) => ({
  role: 'importador',
  account_access_status: 'active',
  deactivated_at: null,
  business_name: 'Mayorista Real C.A.',
  catalog_publish_as_platform: false,
  logo_storage_path: 'https://cdn.example/logo.png',
  ...extra,
});

test('supplier is public only when importer is active and not deactivated', () => {
  assert.equal(isSupplierPubliclyActive(supplier()), true);
  assert.equal(isSupplierPubliclyActive(supplier({ account_access_status: '' })), true);
  assert.equal(isSupplierPubliclyActive(supplier({ account_access_status: 'pending_review' })), false);
  assert.equal(isSupplierPubliclyActive(supplier({ account_access_status: 'rejected' })), false);
  assert.equal(isSupplierPubliclyActive(supplier({ deactivated_at: '2026-01-01' })), false);
  assert.equal(isSupplierPubliclyActive(supplier({ role: 'aliado' })), false);
});

test('product is public only when active and supplier is publicly active', () => {
  assert.equal(isProductPubliclyVisible({ is_active: true, profiles: supplier() }), true);
  assert.equal(isProductPubliclyVisible({ is_active: false, profiles: supplier() }), false);
  assert.equal(isProductPubliclyVisible({ is_active: true, profiles: supplier({ deactivated_at: '2026-01-01' }) }), false);
  assert.equal(isProductPubliclyVisible({ is_active: true, profiles: supplier({ account_access_status: 'draft' }) }), false);
});

test('platform brand masks commercial name and logo', () => {
  const branded = supplier({ catalog_publish_as_platform: true });
  assert.equal(publicSupplierDisplayName(branded), PLATFORM_BRAND);
  assert.equal(publicSupplierLogoPath(branded), null);
  assert.equal(publicSupplierDisplayName(supplier()), 'Mayorista Real C.A.');
  assert.equal(publicSupplierLogoPath(supplier()), 'https://cdn.example/logo.png');
});
