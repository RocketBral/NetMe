import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';

final class _FileOp extends Struct {
  @IntPtr()
  external int window;
  @Uint32()
  external int function;
  external Pointer<Utf16> from;
  external Pointer<Utf16> to;
  @Uint16()
  external int flags;
  @Int32()
  external int aborted;
  external Pointer<Void> names;
  external Pointer<Utf16> title;
}

/// Apaga um arquivo. No Windows, manda para a Lixeira.
Future<void> discard(String path) async {
  if (!Platform.isWindows) {
    await File(path).delete();
    return;
  }
  final run = DynamicLibrary.open('shell32.dll')
      .lookupFunction<Int32 Function(Pointer<_FileOp>), int Function(Pointer<_FileOp>)>(
          'SHFileOperationW');
  // A lista de nomes termina com dois zeros.
  final op = calloc<_FileOp>(), from = '$path\u0000'.toNativeUtf16();
  try {
    op.ref
      ..function = 3 // apagar
      ..from = from
      // Para a Lixeira, sem perguntas nem janelas de progresso ou de erro.
      ..flags = 0x40 | 0x10 | 0x4 | 0x400;
    if (run(op) != 0 || op.ref.aborted != 0) {
      throw FileSystemException('SHFileOperation', path);
    }
  } finally {
    calloc
      ..free(op)
      ..free(from);
  }
}
