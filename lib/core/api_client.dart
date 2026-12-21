import 'package:dio/dio.dart';
import 'package:shared_preferences/shared_preferences.dart';

class ApiClient {
  static const defaultApiUrl = 'https://petie-api.duckdns.org/api/v1';
  final Dio dio;
  final SharedPreferences prefs;
  Future<String?>? _refreshing;
  ApiClient(this.prefs)
    : dio = Dio(
        BaseOptions(
          baseUrl: const String.fromEnvironment(
            'API_URL',
            defaultValue: defaultApiUrl,
          ),
          connectTimeout: const Duration(seconds: 12),
          receiveTimeout: const Duration(seconds: 20),
        ),
      ) {
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          final token = prefs.getString('token');
          if (token != null) options.headers['Authorization'] = 'Bearer $token';
          handler.next(options);
        },
        onError: (error, handler) async {
          if (error.response?.statusCode != 401 ||
              error.requestOptions.extra['retried'] == true ||
              error.requestOptions.path.startsWith('/auth')) {
            handler.next(error);
            return;
          }
          try {
            final token = await (_refreshing ??= _refresh());
            if (token == null) {
              handler.next(error);
              return;
            }
            final request = error.requestOptions;
            request.extra['retried'] = true;
            request.headers['Authorization'] = 'Bearer $token';
            handler.resolve(await dio.fetch(request));
          } catch (_) {
            handler.next(error);
          } finally {
            _refreshing = null;
          }
        },
      ),
    );
  }
  Future<String?> _refresh() async {
    final refreshToken = prefs.getString('refreshToken');
    if (refreshToken == null) return null;
    final response = await Dio(BaseOptions(baseUrl: dio.options.baseUrl))
        .post('/auth/refresh', data: {'refreshToken': refreshToken});
    await prefs.setString('token', response.data['accessToken']);
    await prefs.setString('refreshToken', response.data['refreshToken']);
    return response.data['accessToken'];
  }
}
