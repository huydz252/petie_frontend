/// Rewrites media links saved before the API moved from its public IP to HTTPS.
bool isVideoMediaUrl(String url) {
  final value = url.toLowerCase();
  if (value.startsWith('data:video/mp4')) return true;
  return Uri.tryParse(url)?.path.toLowerCase().endsWith('.mp4') == true;
}

String publicMediaUrl(String url) {
  final uri = Uri.tryParse(url);
  if (uri == null ||
      uri.scheme != 'http' ||
      uri.host != '13.212.26.2' ||
      !(uri.path.startsWith('/api/v1/media/s3/') ||
          uri.path.startsWith('/uploads/'))) {
    return url;
  }
  return uri.replace(scheme: 'https', host: 'petie-api.duckdns.org').toString();
}
