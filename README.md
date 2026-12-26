# NetMe

Diário pessoal de filmes, séries, documentários e reality shows, para Windows e Android.

Projeto pessoal e sem fins comerciais.

- Nota de 0 a 100 e selo por temporada, com a média e o pior selo na página inicial
- Busca em português ou no idioma original, com capas, episódios e duração
- Lista de desejos, datas, repetições e arquivo pessoal
- Relatórios semanais, mensais e anuais, com retrospectiva em 5 estilos
- Sincronização cifrada na rede local, sem servidor
- Detecção opcional do que está tocando no aparelho

## Instalar

Compile com os comandos da seção "Desenvolver". Os arquivos saem em `build/windows/x64/runner/Release` e `build/app/outputs/flutter-apk`.

## Primeiro uso

1. Em **Ajustes**, cole sua chave do TMDB. Ela é gratuita: <https://www.themoviedb.org/settings/api>.
2. Opcional: a chave do Streaming Availability mostra o que entra e sai dos catálogos.
3. Para sincronizar, crie o mesmo usuário e senha nos dois aparelhos, na mesma rede.

## Como funciona

| Pasta | O que tem |
|---|---|
| `lib/core` | Banco local, TMDB, estatísticas, sincronização, backup, detecção e avisos |
| `lib/ui` | Telas e os 5 estilos de retrospectiva |
| `windows/runner/media_snapshot.cpp` | Lê o que está tocando no Windows |
| `android/.../MediaWatcherService.kt` | Lê o que está tocando no Android |

- Cada dado é um registro com horário de edição. Ao sincronizar ou importar, vale o mais recente.
- A sincronização é direta entre os aparelhos, cifrada com uma chave derivada do usuário e da senha.
- Os dados do TMDB se renovam sozinhos antes de 6 meses, como os termos exigem. Os termos também proíbem uso com IA.

## Desenvolver

```
flutter test
dart run tool/fake_tmdb.dart     # servidor fictício, para usar sem chave
flutter build windows --release
flutter build apk --release --target-platform android-arm64,android-x64
```

O percurso completo de teste está em `integration_test/app_test.dart`, com as instruções no topo.
O APK é assinado com a chave de depuração deste PC. Para atualizar o app sem desinstalar, compile sempre no mesmo PC ou configure uma chave própria.

## Créditos

This product uses the TMDB API but is not endorsed or certified by TMDB.

Disponibilidade nos streamings: JustWatch, via TMDB. Entradas e saídas do catálogo: Streaming Availability API, da Movie of the Night.
