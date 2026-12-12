import 'package:flutter_test/flutter_test.dart';
import 'package:myshop/core/config/environment.dart';
import 'package:myshop/firebase_options_prod.dart';
import 'package:myshop/firebase_options_uat.dart';

void main() {
  tearDown(() {
    EnvironmentConfig.init(AppEnvironment.uat);
  });

  group('EnvironmentConfig Firebase separation', () {
    test('UAT selects UatFirebaseOptions for myshop-8bd4d', () {
      EnvironmentConfig.init(AppEnvironment.uat);
      expect(EnvironmentConfig.isUat, isTrue);
      expect(EnvironmentConfig.isProd, isFalse);
      expect(EnvironmentConfig.publicDomain, 'https://myshop-8bd4d.web.app');
      expect(EnvironmentConfig.firebaseOptions.projectId, 'myshop-8bd4d');
      expect(UatFirebaseOptions.android.projectId, 'myshop-8bd4d');
      expect(
        UatFirebaseOptions.android.appId,
        '1:563228964842:android:7be6e0e2c1d72d52242493',
      );
      expect(UatFirebaseOptions.ios.projectId, 'myshop-8bd4d');
      expect(
        UatFirebaseOptions.ios.appId,
        '1:563228964842:ios:b77859f7a74f34fa242493',
      );
      expect(UatFirebaseOptions.ios.iosBundleId, 'com.example.megabaskethub');
      expect(UatFirebaseOptions.macos.iosBundleId, 'com.example.megabaskethub');
      expect(UatFirebaseOptions.web.projectId, 'myshop-8bd4d');
    });

    test('PROD selects ProdFirebaseOptions for mega-basket-hub', () {
      EnvironmentConfig.init(AppEnvironment.prod);
      expect(EnvironmentConfig.isProd, isTrue);
      expect(EnvironmentConfig.isUat, isFalse);
      expect(EnvironmentConfig.publicDomain, 'https://mega-basket-hub.web.app');
      expect(EnvironmentConfig.firebaseOptions.projectId, 'mega-basket-hub');
      expect(
        ProdFirebaseOptions.android.appId,
        '1:123390474291:android:5434169e2330f14e8d8b46',
      );
      expect(
        ProdFirebaseOptions.ios.appId,
        '1:123390474291:ios:407416f592ca4e018d8b46',
      );
      expect(ProdFirebaseOptions.ios.iosBundleId, 'com.example.megabaskethub');
      expect(
        ProdFirebaseOptions.macos.iosBundleId,
        'com.example.megabaskethub',
      );

      for (final opts in [
        ProdFirebaseOptions.web,
        ProdFirebaseOptions.android,
        ProdFirebaseOptions.ios,
        ProdFirebaseOptions.macos,
        ProdFirebaseOptions.windows,
      ]) {
        expect(opts.projectId, 'mega-basket-hub');
        expect(opts.apiKey, isNot(contains('PROD-')));
        expect(opts.appId, startsWith('1:123390474291:'));
      }
    });
  });
}
