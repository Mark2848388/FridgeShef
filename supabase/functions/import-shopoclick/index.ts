import { createClient } from "npm:@supabase/supabase-js@2.49.1";

const cors = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), {
    status,
    headers: { ...cors, "Content-Type": "application/json" },
  });

const asText = (v: unknown): string | null => {
  if (v === null || v === undefined) return null;
  const s = String(v).trim();
  return s.length ? s : null;
};
const asNumber = (v: unknown): number | null => {
  if (v === null || v === undefined || v === "") return null;
  const n = Number(String(v).replace(",", "."));
  return Number.isFinite(n) ? n : null;
};
const asArray = (v: unknown): any[] => Array.isArray(v) ? v : [];
const barcodeVariants = (value: unknown): string[] => {
  const raw = Array.isArray(value) ? value : [value];
  const out = new Set<string>();
  for (const item of raw) {
    const code = asText(item)?.replace(/[^0-9]/g, "");
    if (!code || code.length < 8 || code.length > 14) continue;
    out.add(code);
    if (code.length === 12) out.add(`0${code}`);
    if (code.length === 13 && code.startsWith("0")) out.add(code.slice(1));
  }
  return [...out];
};

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });
  if (req.method !== "POST") return json({ error: "Use POST." }, 405);

  const importSecret = Deno.env.get("IMPORT_SECRET") ?? "";
  if (!importSecret || req.headers.get("Authorization") !== `Bearer ${importSecret}`) {
    return json({ error: "Unauthorized" }, 401);
  }

  const supabaseUrl = Deno.env.get("SUPABASE_URL") ?? "";
  const serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "";
  const feedUrl = Deno.env.get("SHOPOCLICK_FEED_URL") ?? "";
  const cityName = Deno.env.get("SHOPOCLICK_CITY") ?? "";
  if (!supabaseUrl || !serviceKey || !feedUrl || !cityName) {
    return json({
      error: "Configure SUPABASE_URL, SUPABASE_SERVICE_ROLE_KEY, SHOPOCLICK_FEED_URL and SHOPOCLICK_CITY in Edge Function secrets.",
    }, 400);
  }

  let parsedFeedUrl: URL;
  try {
    parsedFeedUrl = new URL(feedUrl);
    if (parsedFeedUrl.protocol !== "https:") throw new Error("HTTPS required");
  } catch {
    return json({ error: "SHOPOCLICK_FEED_URL must be a valid HTTPS URL." }, 400);
  }

  const db = createClient(supabaseUrl, serviceKey, {
    auth: { persistSession: false },
  });
  const started = new Date().toISOString();
  let cityId: string | null = null;
  let importedProducts = 0;
  let importedPrices = 0;
  let importedImages = 0;

  try {
    const response = await fetch(parsedFeedUrl, {
      headers: { "User-Agent": "FridgeChef/3.0 (Shopoclick licensed feed importer)" },
      signal: AbortSignal.timeout(90_000),
    });
    if (!response.ok) throw new Error(`Shopoclick feed returned HTTP ${response.status}`);

    let bytes = new Uint8Array(await response.arrayBuffer());
    if (bytes.length > 2 && bytes[0] === 0x1f && bytes[1] === 0x8b) {
      const stream = new Blob([bytes]).stream().pipeThrough(new DecompressionStream("gzip"));
      bytes = new Uint8Array(await new Response(stream).arrayBuffer());
    }

    const parsed = JSON.parse(new TextDecoder().decode(bytes));
    const dump = parsed?.data && typeof parsed.data === "object" ? parsed.data : parsed;
    const products = asArray(dump?.products);
    const prices = asArray(dump?.prices);
    const stores = asArray(dump?.stores);
    if (!products.length || !prices.length || !stores.length) {
      throw new Error("Unsupported Shopoclick JSON: expected non-empty products, prices and stores arrays.");
    }

    const { data: city, error: cityError } = await db.from("cities")
      .upsert({ name: cityName, country_code: "RU" }, { onConflict: "name" })
      .select("id").single();
    if (cityError) throw cityError;
    cityId = city.id;

    // Product IDs are treated as strings: never assume they are numeric.
    const productIds = new Map<string, string>();
    const sourceProducts = new Map<string, any>();
    for (const p of products) {
      const id = asText(p?.id ?? p?.product_id);
      if (id) sourceProducts.set(id, p);
    }

    for (let i = 0; i < products.length; i += 300) {
      const batch = products.slice(i, i + 300).flatMap((p: any) => {
        const externalId = asText(p?.id ?? p?.product_id);
        if (!externalId) return [];
        const imageUrl = asText(p?.image ?? p?.image_url ?? p?.photo);
        const sourceUrl = asText(p?.store_url ?? p?.product_page_url ?? p?.official_url ?? p?.url ?? p?.source_url ?? p?.product_url ?? p?.link);
        return [{
          external_id: externalId,
          name: asText(p?.name ?? p?.title) ?? "Без названия",
          brand: asText(p?.brand),
          pack_value: asNumber(p?.pack_value ?? p?.amount),
          pack_unit: asText(p?.pack_unit ?? p?.unit),
          category: asText(p?.category),
          image_url: imageUrl,
          source_url: sourceUrl,
          source: "Shopoclick",
          updated_at: new Date().toISOString(),
        }];
      });
      if (!batch.length) continue;
      const { data, error } = await db.from("products")
        .upsert(batch, { onConflict: "external_id" })
        .select("id,external_id");
      if (error) throw error;

      for (const row of data ?? []) {
        const externalId = String(row.external_id);
        productIds.set(externalId, row.id);
        const sourceProduct = sourceProducts.get(externalId);
        const barcodes = barcodeVariants([
          sourceProduct?.barcode, sourceProduct?.ean, sourceProduct?.gtin,
          sourceProduct?.code, sourceProduct?.barcodes,
        ].flatMap((v) => Array.isArray(v) ? v : [v]));
        for (const barcode of barcodes) {
          const { error: barcodeError } = await db.from("product_barcodes")
            .upsert({ barcode, product_id: row.id }, { onConflict: "barcode" });
          if (barcodeError) throw barcodeError;
        }

        const imageUrl = asText(sourceProduct?.image ?? sourceProduct?.image_url ?? sourceProduct?.photo);
        if (imageUrl && /^https:\/\//i.test(imageUrl)) {
          const { error: imageError } = await db.from("product_images").upsert({
            product_id: row.id,
            image_url: imageUrl,
            source: "Shopoclick",
            license: "Provided in Shopoclick data feed; subject to feed terms",
            is_primary: true,
          }, { onConflict: "product_id,image_url" });
          if (imageError) throw imageError;
          importedImages++;
        }
      }
      importedProducts += data?.length ?? 0;
    }

    const storeIds = new Map<string, string>();
    for (const st of stores) {
      const externalId = asText(st?.id ?? st?.store_id);
      if (!externalId) continue;
      const name = asText(st?.name ?? st?.store_name ?? st?.chain) ?? "Магазин";
      const chain = asText(st?.chain ?? st?.network ?? st?.name) ?? "Неизвестная сеть";
      const { data, error } = await db.from("stores").upsert({
        city_id: cityId,
        external_id: externalId,
        name,
        chain,
      }, { onConflict: "city_id,external_id" }).select("id").single();
      if (error) throw error;
      storeIds.set(externalId, data.id);
    }

    const observations: any[] = [];
    for (const p of prices) {
      const productExternalId = asText(p?.product_id ?? p?.productId);
      const storeExternalId = asText(p?.store_id ?? p?.storeId);
      const productId = productExternalId ? productIds.get(productExternalId) : null;
      const storeId = storeExternalId ? storeIds.get(storeExternalId) : null;
      const value = asNumber(p?.price ?? p?.value);
      const date = asText(p?.date ?? p?.observed_on ?? p?.observed_at);
      if (!productId || !storeId || !value || value <= 0 || !date) continue;

      const sourceProduct = productExternalId ? sourceProducts.get(productExternalId) : null;
      const packValue = asNumber(sourceProduct?.pack_value ?? sourceProduct?.amount);
      const packUnit = (asText(sourceProduct?.pack_unit ?? sourceProduct?.unit) ?? "").toLowerCase();
      let unitPrice = asNumber(p?.unit_price ?? p?.price_per_unit ?? p?.price_per_kg ?? p?.price_per_l);
      let unit = asText(p?.unit ?? p?.unit_type)
        ?? (p?.price_per_kg != null ? "kg" : p?.price_per_l != null ? "l" : null);
      if (unitPrice === null && packValue && packValue > 0) {
        if (["g", "гр", "г"].includes(packUnit)) {
          unitPrice = value * 1000 / packValue;
          unit = "kg";
        } else if (["ml", "мл"].includes(packUnit)) {
          unitPrice = value * 1000 / packValue;
          unit = "l";
        } else if (["kg", "кг"].includes(packUnit)) {
          unitPrice = value / packValue;
          unit = "kg";
        } else if (["l", "л"].includes(packUnit)) {
          unitPrice = value / packValue;
          unit = "l";
        }
      }

      observations.push({
        product_id: productId,
        store_id: storeId,
        city_id: cityId,
        price: value,
        currency: asText(p?.currency) ?? "RUB",
        unit_price: unitPrice,
        unit,
        observed_on: date.slice(0, 10),
        source: "Shopoclick",
        source_url: asText(p?.store_url ?? p?.product_page_url ?? p?.official_url ?? p?.url ?? p?.source_url ?? p?.product_url ?? p?.link)
          ?? asText(sourceProduct?.store_url ?? sourceProduct?.product_page_url ?? sourceProduct?.official_url ?? sourceProduct?.url ?? sourceProduct?.source_url ?? sourceProduct?.product_url ?? sourceProduct?.link),
      });
    }

    for (let i = 0; i < observations.length; i += 500) {
      const { data, error } = await db.from("price_observations")
        .upsert(observations.slice(i, i + 500), {
          onConflict: "product_id,store_id,city_id,observed_on,source",
        }).select("id");
      if (error) throw error;
      importedPrices += data?.length ?? 0;
    }

    const attribution = dump?.attribution ?? null;
    const attributionText = typeof attribution === "string"
      ? attribution
      : asText(attribution?.text ?? attribution?.label);
    const attributionUrl = typeof attribution === "object"
      ? asText(attribution?.url)
      : null;

    const { error: logError } = await db.from("price_update_logs").insert({
      city_id: cityId,
      source: "Shopoclick",
      status: "success",
      imported_products: importedProducts,
      imported_prices: importedPrices,
      message: `Imported feed for ${cityName}. ${attributionText ?? ""} ${attributionUrl ?? ""}`.trim(),
      started_at: started,
      finished_at: new Date().toISOString(),
    });
    if (logError) throw logError;

    return json({
      ok: true,
      source: "Shopoclick",
      city: cityName,
      importedProducts,
      importedPrices,
      importedImages,
      attribution: attributionText,
      attributionUrl,
    });
  } catch (error) {
    await db.from("price_update_logs").insert({
      city_id: cityId,
      source: "Shopoclick",
      status: "error",
      imported_products: importedProducts,
      imported_prices: importedPrices,
      message: String(error),
      started_at: started,
      finished_at: new Date().toISOString(),
    });
    return json({ error: String(error), importedProducts, importedPrices }, 500);
  }
});
