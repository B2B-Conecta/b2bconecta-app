/** Shared public visibility for crawlers and the public catalog sample. */

export const PLATFORM_BRAND = 'B2B Conecta';

export function ownerProfile(row) {
  const raw = row?.profiles ?? row?.owner ?? row;
  if (Array.isArray(raw)) return raw[0] && typeof raw[0] === 'object' ? raw[0] : null;
  if (raw && typeof raw === 'object' && ('role' in raw || 'business_name' in raw || 'account_access_status' in raw)) {
    return raw;
  }
  return null;
}

/** Mayorista visible: rol importador, no dado de baja y acceso activo. */
export function isSupplierPubliclyActive(provider) {
  const p = provider && typeof provider === 'object' ? provider : null;
  if (!p) return false;
  if (p.role !== 'importador') return false;
  if (p.deactivated_at) return false;
  const status = String(p.account_access_status ?? '').trim();
  return status === '' || status === 'active';
}

export function publishesAsPlatform(provider) {
  const flag = provider?.catalog_publish_as_platform;
  return flag === true || String(flag ?? '').trim().toLowerCase() === 'true';
}

export function publicSupplierDisplayName(provider) {
  if (!isSupplierPubliclyActive(provider)) return '';
  if (publishesAsPlatform(provider)) return PLATFORM_BRAND;
  return typeof provider?.business_name === 'string' ? provider.business_name.trim() : '';
}

export function publicSupplierLogoPath(provider) {
  if (!isSupplierPubliclyActive(provider) || publishesAsPlatform(provider)) return null;
  const logo = String(provider?.logo_storage_path ?? '').trim();
  return logo || null;
}

/** Producto publicado: activo y dueño con acceso público. */
export function isProductPubliclyVisible(product, provider) {
  if (!product || product.is_active !== true) return false;
  return isSupplierPubliclyActive(provider ?? ownerProfile(product));
}
