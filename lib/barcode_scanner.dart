import 'dart:async';
import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'product_data.dart';
import 'media.dart';
import 'store.dart';

class BarcodeScannerPage extends StatefulWidget {
  const BarcodeScannerPage({super.key});
  @override
  State<BarcodeScannerPage> createState() => _BarcodeScannerPageState();
}

class _BarcodeScannerPageState extends State<BarcodeScannerPage> {
  final MobileScannerController controller = MobileScannerController(
    detectionSpeed: DetectionSpeed.noDuplicates,
    formats: const [BarcodeFormat.ean13, BarcodeFormat.ean8,
      BarcodeFormat.upcA, BarcodeFormat.upcE, BarcodeFormat.code128, BarcodeFormat.itf, BarcodeFormat.qrCode],
  );
  bool handling = false;
  String? error;

  @override
  void dispose() {
    unawaited(controller.dispose());
    super.dispose();
  }

  String _extractProductCode(String raw) {
    if (RegExp(r'^\d{8,14}$').hasMatch(raw)) return raw;
    // QR labels may wrap a GTIN in a URL or key/value payload. Do not extract
    // arbitrary digits from unrelated QR content.
    final match = RegExp(r'(?:gtin|barcode|ean|product_code)[=: /]+(\d{8,14})', caseSensitive: false).firstMatch(raw);
    return match?.group(1) ?? '';
  }

  Future<void> _detected(BarcodeCapture capture) async {
    if (!mounted || handling) return;
    final code = capture.barcodes
        .map((b) => _extractProductCode(b.rawValue?.trim() ?? ''))
        .firstWhere((v) => v.isNotEmpty, orElse: () => '');
    if (code.isEmpty) return;
    setState(() { handling = true; error = null; });
    await controller.stop();
    try {
      final p = await ProductData.byBarcode(code);
      if (!mounted) return;
      if (p == null) {
        final manual = await _unknown(code);
        if (manual != null && mounted) {
          Store.addScanHistory({'barcode': code, 'name': manual.name, 'found': false});
          Navigator.pop(context, manual);
          return;
        }
        await controller.start();
        if (mounted) setState(() => handling = false);
        return;
      }
      final name = (p['product_name'] ?? '').toString().trim();
      if (name.isEmpty) throw Exception('У товара нет названия в базе');
      final canonicalCode = (p['barcode'] ?? code).toString();
      final sourceName = (p['source'] ?? 'Open Food Facts').toString();
      final productLink = (p['product_url'] ?? (sourceName == 'Shopoclick' ? null : 'https://world.openfoodfacts.org/product/$code'))?.toString();
      final product = Product(name,
        qty: (p['quantity'] ?? '').toString(),
        barcode: canonicalCode,
        brand: (p['brands'] ?? '').toString(),
        imageUrl: ProductData.imageFor(p),
        productUrl: productLink,
        source: sourceName,
      );
      List<ProductPrice> prices = [];
      if (Store.city.trim().isNotEmpty) {
        try {
          prices = await ProductData.pricesByBarcode(canonicalCode, Store.city, productInfo: p);
        } catch (_) {
          // A failed price provider must never prevent adding the scanned product.
        }
      }
      Store.addScanHistory({'barcode': code, 'name': name, 'found': true});
      if (!mounted) return;
      final accepted = await showDialog<bool>(context: context,
        builder: (c) => AlertDialog(
          title: Text(name),
          content: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start, children: [
              if (product.imageUrl != null)
                ClipRRect(borderRadius: BorderRadius.circular(12),
                  child: Image.network(product.imageUrl!, height: 150, width: double.infinity,
                    fit: BoxFit.contain,
                    errorBuilder: (_, __, ___) => const Icon(Icons.fastfood, size: 54)))
              else
                const Center(child: Icon(Icons.fastfood, size: 54)),
              if (product.brand?.isNotEmpty == true) Text('Бренд: ${product.brand}'),
              if (product.qty.isNotEmpty) Text('Упаковка: ${product.qty}'),
              Text('Штрихкод: $code'),
              if ((p['ingredients_text'] ?? '').toString().trim().isNotEmpty) ...[
                const SizedBox(height: 8),
                Text('Состав: ${p['ingredients_text']}'),
              ],
              const SizedBox(height: 12),
              const Text('Цены в выбранном городе',
                style: TextStyle(fontWeight: FontWeight.w700)),
              if (Store.city.trim().isEmpty)
                const Text('Укажи город в настройках, чтобы искать цены.')
              else if (prices.isEmpty)
                const Text('Подтверждённых наблюдений для этого товара и города не найдено.')
              else
                for (final price in prices.take(8))
                  ListTile(
                    dense: true, contentPadding: EdgeInsets.zero,
                    title: Text('${price.isOlderThan72Hours ? '~' : ''}${price.price.toStringAsFixed(2)} ${price.currency} · ${price.store}'),
                    subtitle: Text('${price.city} · ${price.observedAt?.toIso8601String().substring(0, 10) ?? 'дата неизвестна'} · ${price.source}${price.isFresh ? ' · актуальная' : ' · устаревшая'}'),
                    trailing: price.url == null ? null : const Icon(Icons.open_in_new, size: 18),
                    onTap: price.url == null ? null : () => Media.open(Uri.parse(price.url!)),
                  ),
            ])),
          actions: [
            if (product.productUrl != null && product.productUrl!.startsWith('https://'))
              TextButton(onPressed: () => Media.open(Uri.parse(product.productUrl!)),
                child: Text('Открыть товар: ${product.source ?? 'магазин'}')),
            if (prices.any((price) => price.source.contains('Shopoclick')))
              TextButton(onPressed: () => Media.open(Uri.parse('https://shopoclick.ru')),
                child: const Text('Цены: Shopoclick')),
            TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Отмена')),
            FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Добавить')),
          ],
        ));
      if (accepted == true && mounted) {
        Navigator.pop(context, product);
      } else if (mounted) {
        await controller.start();
        setState(() => handling = false);
      }
    } catch (e) {
      if (!mounted) return;
      setState(() { error = '$e'; handling = false; });
      await controller.start();
    }
  }

  Future<Product?> _unknown(String code) async {
    final name = TextEditingController();
    final qty = TextEditingController();
    final result = await showDialog<Product>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Товар не найден'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          Text('Штрихкод: $code'),
          const SizedBox(height: 10),
          TextField(controller: name, decoration: const InputDecoration(labelText: 'Название товара')),
          TextField(controller: qty, decoration: const InputDecoration(labelText: 'Вес / объём')),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: const Text('Отмена')),
          FilledButton(onPressed: () {
            if (name.text.trim().isEmpty) return;
            Navigator.pop(c, Product(name.text.trim(), qty: qty.text.trim(),
              barcode: code, source: 'Добавлено вручную'));
          }, child: const Text('Добавить')),
        ],
      ),
    );
    name.dispose();
    qty.dispose();
    return result;
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Сканер штрихкода'),
      actions: [IconButton(onPressed: () => controller.toggleTorch(),
        icon: const Icon(Icons.flash_on))]),
    body: Stack(fit: StackFit.expand, children: [
      MobileScanner(controller: controller, onDetect: _detected),
      Center(child: Container(width: 280, height: 170,
        decoration: BoxDecoration(border: Border.all(color: Colors.white, width: 3),
          borderRadius: BorderRadius.circular(18)))),
      if (handling) const Center(child: CircularProgressIndicator()),
      if (error != null) Positioned(left: 16, right: 16, bottom: 28,
        child: Card(child: Padding(padding: const EdgeInsets.all(12),
          child: Text(error!, style: const TextStyle(color: Colors.red))))),
      const Positioned(left: 20, right: 20, bottom: 72,
        child: Text('Наведите камеру на штрихкод или QR с GTIN продукта',
          textAlign: TextAlign.center,
          style: TextStyle(color: Colors.white, fontWeight: FontWeight.w700,
            shadows: [Shadow(blurRadius: 8, color: Colors.black)]))),
    ]),
  );
}
