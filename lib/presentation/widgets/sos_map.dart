import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:url_launcher/url_launcher.dart';

class SosMapMarker {
  final String id;
  final String label;
  final LatLng point;
  final VoidCallback onTap;

  const SosMapMarker({
    required this.id,
    required this.label,
    required this.point,
    required this.onTap,
  });
}

class SosMap extends StatelessWidget {
  static const _apiKey = String.fromEnvironment('CARTO_BASEMAP_API_KEY');

  final LatLng center;
  final List<SosMapMarker> markers;

  const SosMap({super.key, required this.center, required this.markers});

  @override
  Widget build(BuildContext context) => FlutterMap(
    options: MapOptions(initialCenter: center, initialZoom: 13, maxZoom: 19),
    children: [
      if (_apiKey.isNotEmpty)
        TileLayer(
          urlTemplate: 'https://basemaps.cartocdn.com/rastertiles/light_all/{z}/{x}/{y}.png?key={apiKey}',
          additionalOptions: const {'apiKey': _apiKey},
          tileProvider: NetworkTileProvider(
            cachingProvider: const DisabledMapCachingProvider(),
          ),
          userAgentPackageName: 'com.example.petie',
          maxNativeZoom: 19,
          tileBuilder: (context, tile, image) => image.loadError
              ? const ColoredBox(
                  color: Color(0xFFE8EFE9),
                  child: Center(
                    child: Icon(Icons.cloud_off, color: Colors.grey),
                  ),
                )
              : tile,
        ),
      MarkerLayer(
        markers: markers
            .map(
              (marker) => Marker(
                key: ValueKey(marker.id),
                point: marker.point,
                width: 48,
                height: 48,
                alignment: Alignment.topCenter,
                child: IconButton(
                  tooltip: marker.label,
                  onPressed: marker.onTap,
                  style: IconButton.styleFrom(
                    backgroundColor: Colors.white,
                    foregroundColor: const Color(0xFFE63946),
                  ),
                  icon: const Icon(Icons.pets),
                ),
              ),
            )
            .toList(),
      ),
      Align(
        alignment: Alignment.bottomRight,
        child: Material(
          color: Colors.white,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
            child: Wrap(
              alignment: WrapAlignment.end,
              spacing: 6,
              children: [
                _credit(
                  context,
                  '© OpenStreetMap contributors',
                  'https://www.openstreetmap.org/copyright',
                ),
                _credit(context, '© CARTO', 'https://carto.com/attribution/'),
              ],
            ),
          ),
        ),
      ),
      if (_apiKey.isEmpty)
        const Align(
          alignment: Alignment.topCenter,
          child: Card(
            child: Padding(
              padding: EdgeInsets.all(8),
              child: Text('Chưa cấu hình khóa bản đồ CARTO.'),
            ),
          ),
        ),
    ],
  );

  Widget _credit(BuildContext context, String label, String url) => InkWell(
    onTap: () async {
      final messenger = ScaffoldMessenger.of(context);
      try {
        if (await launchUrl(
          Uri.parse(url),
          mode: LaunchMode.externalApplication,
        )) {
          return;
        }
      } catch (_) {
        // Keep the map usable when no browser can handle the link.
      }
      if (messenger.mounted) {
        messenger.showSnackBar(
          const SnackBar(
            content: Text(
              'Không mở được liên kết bản quyền. Hãy kiểm tra kết nối mạng.',
            ),
          ),
        );
      }
    },
    child: Text(
      label,
      style: const TextStyle(fontSize: 11, color: Colors.black87),
    ),
  );
}
