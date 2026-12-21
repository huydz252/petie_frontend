/// Rewrites media links saved before the API moved from its public IP to HTTPS.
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
