// يوقّع servers.json بمفتاح Ed25519 حتى التطبيق يرفض أي قائمة مزوّرة.
//   dart run tools/sign_servers.dart keygen <ملف_المفتاح_الخاص>   (مرة وحدة، المفتاح يبقى خارج المستودع)
//   dart run tools/sign_servers.dart sign   <ملف_المفتاح_الخاص>   (بعد كل تعديل على servers.json)
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:pinenacl/ed25519.dart';

void main(List<String> args) {
  if (args.length != 2) {
    stderr.writeln('usage: sign_servers.dart keygen|sign <private-key-file>');
    exit(2);
  }
  final keyFile = File(args[1]);
  if (args[0] == 'keygen') {
    if (keyFile.existsSync()) {
      stderr.writeln('المفتاح موجود أصلاً: ${keyFile.path}');
      exit(1);
    }
    final sk = SigningKey.generate();
    keyFile.writeAsStringSync(base64.encode(sk.seed.asTypedList));
    stdout.writeln('PUBLIC KEY (حطه بـlib/remote_servers.dart):');
    stdout.writeln(base64.encode(sk.verifyKey.asTypedList));
    return;
  }
  if (args[0] == 'sign') {
    final sk = SigningKey(seed: Uint8List.fromList(base64.decode(keyFile.readAsStringSync().trim())));
    final body = File('servers.json').readAsBytesSync();
    final sig = sk.sign(body).signature;
    File('servers.json.sig').writeAsStringSync(base64.encode(sig.asTypedList));
    stdout.writeln('signed servers.json (${body.length} bytes) -> servers.json.sig');
    return;
  }
  stderr.writeln('unknown command');
  exit(2);
}
