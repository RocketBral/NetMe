# Motor de vídeo completo no Windows

Cópia do pacote [media_kit_libs_windows_video](https://pub.dev/packages/media_kit_libs_windows_video) 1.0.11
que usa o libmpv completo, das versões para Windows indicadas em <https://mpv.io/installation>
([shinchiro/mpv-winbuild-cmake](https://github.com/shinchiro/mpv-winbuild-cmake)). Ele abre também TrueHD,
RealMedia, ProRes e legendas SMI, SUB e PGS. Só mudou o `windows/CMakeLists.txt`.

- O arquivo é baixado na primeira compilação, conferido pelo SHA-256 e guardado em `motor/`, fora do git.
- O GitHub apaga as versões antigas. Se o download falhar, pegue o `mpv-dev-x86_64` mais novo da mesma página e
  atualize o nome, o endereço e o SHA-256 no `CMakeLists.txt`.
- Esse motor é compilado em GPL. Quem distribuir o programa pronto precisa seguir essa licença.
