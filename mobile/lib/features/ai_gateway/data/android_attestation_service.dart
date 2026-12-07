import 'package:flutter/services.dart';

enum KeySecurityLevel {
  strongbox('strongbox', true),
  tee('tee', true),
  software('software', false),
  unknown('unknown', false);

  const KeySecurityLevel(this.wireName, this.isHardwareBacked);
  final String wireName;
  final bool isHardwareBacked;

  static KeySecurityLevel parse(String? raw) {
    return switch (raw) {
      'strongbox' => KeySecurityLevel.strongbox,
      'tee' => KeySecurityLevel.tee,
      'software' => KeySecurityLevel.software,
      _ => KeySecurityLevel.unknown,
    };
  }
}

class DeviceKeyAttestationInfo {
  const DeviceKeyAttestationInfo({
    required this.exists,
    required this.alias,
    required this.algorithm,
    required this.keySize,
    required this.securityLevel,
    required this.isInsideSecureHardware,
    required this.privateKeyExportable,
    required this.androidApiLevel,
    required this.publicKeySpkiBase64,
    required this.publicKeySha256,
  });

  final bool exists;
  final String alias;
  final String algorithm;
  final int keySize;
  final KeySecurityLevel securityLevel;
  final bool isInsideSecureHardware;
  final bool privateKeyExportable;
  final int androidApiLevel;
  final String publicKeySpkiBase64;
  final String publicKeySha256;

  factory DeviceKeyAttestationInfo.fromChannelMap(Map<Object?, Object?> map) {
    return DeviceKeyAttestationInfo(
      exists: map['exists'] == true,
      alias: (map['alias'] as String?) ?? '',
      algorithm: (map['algorithm'] as String?) ?? '',
      keySize: (map['keySize'] as int?) ?? 0,
      securityLevel: KeySecurityLevel.parse(map['keySecurityLevel'] as String?),
      isInsideSecureHardware: map['isInsideSecureHardware'] == true,
      privateKeyExportable: map['privateKeyExportable'] == true,
      androidApiLevel: (map['androidApiLevel'] as int?) ?? 0,
      publicKeySpkiBase64: (map['publicKeySpkiBase64'] as String?) ?? '',
      publicKeySha256: (map['publicKeySha256'] as String?) ?? '',
    );
  }

  Map<String, Object?> toJson() => <String, Object?>{
        'exists': exists,
        'alias': alias,
        'algorithm': algorithm,
        'key_size': keySize,
        'key_security_level': securityLevel.wireName,
        'is_inside_secure_hardware': isInsideSecureHardware,
        'private_key_exportable': privateKeyExportable,
        'android_api_level': androidApiLevel,
        'public_key_sha256': publicKeySha256,
      };
}

class PlayIntegrityTokenResult {
  const PlayIntegrityTokenResult({
    required this.ok,
    this.token,
    this.errorCode,
    this.errorMessage,
  });

  final bool ok;
  final String? token;
  final int? errorCode;
  final String? errorMessage;

  factory PlayIntegrityTokenResult.fromChannelMap(Map<Object?, Object?> map) {
    return PlayIntegrityTokenResult(
      ok: map['ok'] == true,
      token: map['token'] as String?,
      errorCode: map['errorCode'] as int?,
      errorMessage: map['errorMessage'] as String?,
    );
  }
}

/// Abstract bridge for native AndroidKeyStore + Google Play Integrity APIs.
abstract class AndroidAttestationBridge {
  Future<DeviceKeyAttestationInfo> ensureKeyPair({String? alias});
  Future<DeviceKeyAttestationInfo> getKeySecurityInfo({String? alias});
  Future<String> signPayload(String payload, {String? alias});
  Future<bool> verifySignatureLocal(
    String payload,
    String signatureBase64, {
    String? alias,
  });
  Future<PlayIntegrityTokenResult> requestPlayIntegrityToken({
    required String nonce,
    int? cloudProjectNumber,
  });
  Future<bool> deleteKeyPair({String? alias});
}

class MethodChannelAndroidAttestationBridge
    implements AndroidAttestationBridge {
  MethodChannelAndroidAttestationBridge({MethodChannel? channel})
      : _channel = channel ??
            const MethodChannel(
              'com.flashcardquiz.flashcard_quiz_app/attestation_keystore',
            );

  final MethodChannel _channel;

  @override
  Future<DeviceKeyAttestationInfo> ensureKeyPair({String? alias}) async {
    final result = await _channel.invokeMapMethod<Object?, Object?>(
      'ensureKeyPair',
      <String, Object?>{'alias': ?alias},
    );
    return DeviceKeyAttestationInfo.fromChannelMap(
      result ?? const <Object?, Object?>{},
    );
  }

  @override
  Future<DeviceKeyAttestationInfo> getKeySecurityInfo({String? alias}) async {
    final result = await _channel.invokeMapMethod<Object?, Object?>(
      'getKeySecurityInfo',
      <String, Object?>{'alias': ?alias},
    );
    return DeviceKeyAttestationInfo.fromChannelMap(
      result ?? const <Object?, Object?>{},
    );
  }

  @override
  Future<String> signPayload(String payload, {String? alias}) async {
    final sig = await _channel.invokeMethod<String>(
      'signPayload',
      <String, Object?>{
        'payload': payload,
        'alias': ?alias,
      },
    );
    if (sig == null || sig.isEmpty) {
      throw PlatformException(
        code: 'EMPTY_SIGNATURE',
        message: 'AndroidKeyStore returned an empty ECDSA signature.',
      );
    }
    return sig;
  }

  @override
  Future<bool> verifySignatureLocal(
    String payload,
    String signatureBase64, {
    String? alias,
  }) async {
    final ok = await _channel.invokeMethod<bool>(
      'verifySignatureLocal',
      <String, Object?>{
        'payload': payload,
        'signatureBase64': signatureBase64,
        'alias': ?alias,
      },
    );
    return ok == true;
  }

  @override
  Future<PlayIntegrityTokenResult> requestPlayIntegrityToken({
    required String nonce,
    int? cloudProjectNumber,
  }) async {
    final result = await _channel.invokeMapMethod<Object?, Object?>(
      'requestPlayIntegrityToken',
      <String, Object?>{
        'nonce': nonce,
        'cloudProjectNumber': ?cloudProjectNumber,
      },
    );
    return PlayIntegrityTokenResult.fromChannelMap(
      result ?? const <Object?, Object?>{},
    );
  }

  @override
  Future<bool> deleteKeyPair({String? alias}) async {
    final ok = await _channel.invokeMethod<bool>(
      'deleteKeyPair',
      <String, Object?>{'alias': ?alias},
    );
    return ok == true;
  }
}
