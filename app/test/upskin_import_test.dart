import 'dart:convert';
import 'dart:typed_data';
import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ultrapod_lite/core/skin/skin_model.dart';

void main() {
  test('SkinController imports valid .upskin ZIP with nested folder and textures', () async {
    final controller = SkinController();
    final skinJson = jsonEncode({
      'id': 'test-emerald-pod',
      'name': '翡翠绿测试皮肤',
      'version': '1.2.0',
      'author': 'UnitTest',
      'layout': {
        'hardwareModeHideWheel': true,
        'screenCornerRadius': 18,
      },
      'colors': {
        'chassis': '#0B2B26',
        'screenBg': '#051F20',
        'accent': '#2DD4BF',
      },
    });

    final fakeChassisPng = Uint8List.fromList([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A]);
    final fakeWheelPng = Uint8List.fromList([0x89, 0x50, 0x4E, 0x47, 0x1A, 0x0A]);

    final archive = Archive()
      ..addFile(
        ArchiveFile(
          'emerald_pod/skin.json',
          utf8.encode(skinJson).length,
          utf8.encode(skinJson),
        ),
      )
      ..addFile(
        ArchiveFile(
          'emerald_pod/assets/chassis_bg.png',
          fakeChassisPng.length,
          fakeChassisPng,
        ),
      )
      ..addFile(
        ArchiveFile(
          'emerald_pod/assets/wheel_bg.png',
          fakeWheelPng.length,
          fakeWheelPng,
        ),
      );

    final zipBytes = Uint8List.fromList(ZipEncoder().encode(archive));
    final err = await controller.importUpskinBytes(
      zipBytes,
      persist: false,
      registerFont: false,
    );

    expect(err, isNull);
    expect(controller.current.id, 'test-emerald-pod');
    expect(controller.current.name, '翡翠绿测试皮肤');
    expect(controller.current.isBuiltin, isFalse);
    expect(controller.current.hardwareModeHideWheel, isTrue);
    expect(controller.current.chassisBgBytes, equals(fakeChassisPng));
    expect(controller.current.wheelBgBytes, equals(fakeWheelPng));

    await controller.removeCustomSkin('test-emerald-pod');
    expect(controller.current.id, isNot('test-emerald-pod'));
    controller.dispose();
  });

  test('SkinController rejects corrupted or missing-skin.json .upskin files', () async {
    final controller = SkinController();

    final badErr = await controller.importUpskinBytes(
      Uint8List.fromList([1, 2, 3, 4, 5]),
      persist: false,
    );
    expect(badErr, isNotNull);

    final emptyZip = Archive()
      ..addFile(ArchiveFile('readme.txt', 5, utf8.encode('hello')));
    final missingJsonErr = await controller.importUpskinBytes(
      Uint8List.fromList(ZipEncoder().encode(emptyZip)),
      persist: false,
    );
    expect(missingJsonErr, contains('skin.json'));

    controller.dispose();
  });
}
