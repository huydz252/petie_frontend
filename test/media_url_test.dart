import 'package:flutter_test/flutter_test.dart';
import 'package:petie/core/media_url.dart';

void main() {
  test('video media URLs recognize stored MP4 links and demo data URLs', () {
    expect(isVideoMediaUrl('https://media.example/clip.mp4?token=one'), isTrue);
    expect(isVideoMediaUrl('data:video/mp4;base64,AAAA'), isTrue);
    expect(isVideoMediaUrl('https://media.example/cover.jpg'), isFalse);
  });

  test('old Petie S3 media URLs use the current HTTPS API', () {
    expect(
      publicMediaUrl(
        'http://13.212.26.2/api/v1/media/s3/1a38ccd2-f9eb-4c73-809c-28d56c0556d6.jpg',
      ),
      'https://petie-api.duckdns.org/api/v1/media/s3/1a38ccd2-f9eb-4c73-809c-28d56c0556d6.jpg',
    );
  });

  test('external links and non-media API paths are preserved', () {
    expect(
      publicMediaUrl('https://images.example/pet.jpg'),
      'https://images.example/pet.jpg',
    );
    expect(
      publicMediaUrl('http://13.212.26.2/api/v1/auth/login'),
      'http://13.212.26.2/api/v1/auth/login',
    );
  });
}
