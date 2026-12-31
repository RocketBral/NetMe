# NetMe

Diário pessoal de filmes, séries, documentários e reality shows, para Windows e Android.

Projeto pessoal e sem fins comerciais.

Personal log of movies, series, documentaries and reality shows, for Windows and Android. The app is available in English: [how to install on Android](docs/install-android.md).

- Nota de 0 a 100 e selo por temporada, com a média e o pior selo na página inicial
- Busca em português ou no idioma original, com capas, episódios e duração
- Início em blocos, como nos streamings, com filtro por categoria
- Minha Lista, datas, repetições e acervo pessoal
- Perfis com PIN, senha ou biometria
- Títulos ocultos, que só aparecem para quem segura o perfil e arrasta até o cadeado
- Relatórios semanais, mensais e anuais, com retrospectiva animada em 9 temas, cada um com a sua música
- Concluídos: tudo que você já terminou, em blocos e com filtros. A obra fica lá mesmo se o vídeo for apagado, e às vezes volta no Início, em "Ver novamente"
- Sincronização cifrada na rede local, sem servidor
- Detecção opcional do que está tocando no aparelho, com o selo AUTO no que ela registrou
- Em português, inglês e espanhol, com a tela inicial que você escolher
- Capas guardadas no aparelho ou só pela internet, com o espaço usado à vista em **Ajustes > Armazenamento**
- Reprodutor de vídeo para seus arquivos, ligado aos registros

## Instalar

No Android, baixe o APK em [Releases](https://github.com/RocketBral/NetMe/releases). Ele serve para aparelhos de 64 bits (arm64).

São dois arquivos:

- `NetMe-VERSÃO.apk`: abre direto no aparelho. Vem sem a detecção automática, que precisa do acesso a notificações. O Google Play Protect [bloqueia a instalação por arquivo](https://developers.google.com/android/play-protect/warning-dev-guidance) de apps que declaram esse acesso.
- `NetMe-VERSÃO-com-deteccao.apk`: completo, para instalar pelo cabo. Um instala por cima do outro, sem perder dados, mas o primeiro tira a detecção.

Passo a passo: [português](docs/instalar-android.md) · [English](docs/install-android.md)

No Windows, compile com os comandos da seção "Desenvolver". Os arquivos saem em `build/windows/x64/runner/Release` e `build/app/outputs/flutter-apk`.

Para ter um instalador, com atalho no menu Iniciar, use o [Inno Setup 6](https://jrsoftware.org/isinfo.php) depois de compilar: `ISCC windows\installer\netme.iss /DVersion=1.6.0`. Ele sai em `dist`.

## Primeiro uso

1. Em **Ajustes > Chaves de API**, cole sua chave do TMDB. Ela é gratuita: <https://www.themoviedb.org/settings/api>.
2. Opcional: a chave do Streaming Availability mostra o que entra e sai dos catálogos.
3. Para sincronizar, crie o mesmo usuário e senha nos dois aparelhos, na mesma rede.

## Reprodutor de vídeo

A aba **Vídeos** procura os vídeos do aparelho. No Windows, começa pelas pastas Vídeos e Downloads, e você adiciona outras em **Onde procurar**. No Android, na primeira vez, o sistema pede a permissão "Acesso a todos os arquivos", necessária para ler as legendas ao lado dos vídeos. Em **Ajustes > Reprodutor de vídeo** você escolhe as pastas.

- Abre os formatos comuns (MKV, MP4, AVI, MOV, TS, WMV, FLV, RMVB) e legendas SRT, ASS, SMI, VTT, SUB e PGS
- Legendas da mesma pasta com o mesmo título entram sozinhas, também em codificações antigas
- Escolha de áudio e legenda, com sincronia, velocidade, cor, tamanho e fundo da legenda
- Tradução das legendas do inglês para o português no próprio aparelho, sem internet. Com o app em português, o botão **Traduzir** aparece ao lado da legenda ligada
- Decodificador automático, HW+, HW ou SW
- No Windows: clique pausa, clique duplo ou F abre em tela cheia, a roda do mouse muda o volume. Os outros atalhos estão nos 3 pontinhos. Com o mouse em cima da barra de reprodução aparece o quadro daquela posição
- Gestos no Android: deslize para os lados para avançar ou voltar vendo os quadros, no lado esquerdo para o brilho e no direito para o volume; toque duas vezes para pular alguns segundos
- Segure a tela para acelerar e solte para voltar ao normal. Sem soltar, deslize para os lados para trocar a velocidade ou para baixo para mantê-la. O app lembra a última velocidade usada assim
- Repetição do vídeo ou da pasta toda, e preenchimento da tela que muda a cada toque (segure para ver a lista)
- Barra de reprodução com efeitos, como sabre de luz, onda, sonar, pulso cardíaco e um espectro que reage ao som, nos 3 pontinhos
- Tempos separados para voltar e para avançar
- Renomear, apagar e ver os detalhes de cada vídeo. No Windows, o apagado vai para a Lixeira
- O nome do arquivo liga o vídeo ao título. Se ele não está na biblioteca e há chave do TMDB, o app procura lá, enviando só o nome lido de arquivos com jeito de filme ou episódio. O botão do disco mostra a obra e deixa trocar. Ao chegar a 95%, com pelo menos metade assistida, o app marca como visto
- "Continuar" mostra vídeos de 5 minutos ou mais. Segure um deles para marcar como concluído, renomear, apagar ou ver os detalhes

## Como funciona

| Pasta | O que tem |
|---|---|
| `lib/core` | Banco local, TMDB, estatísticas, sincronização, backup, detecção e avisos |
| `lib/ui` | Telas; em `recap/`, os 9 temas da retrospectiva |
| `lib/ui/player` | Reprodutor de vídeo |
| `packages/media_kit_libs_android_video` | Motor de vídeo completo do Android, em LGPL |
| `packages/media_kit_libs_windows_video` | Motor de vídeo completo do Windows, em GPL. A primeira compilação baixa 32 MB |
| `native/translator` | Tradutor de legendas, em C++, para Android e Windows. As regras do texto ficam em `lib/core/translate_text.dart` |
| `assets/translate` | Modelo de tradução do Firefox, em MPL 2.0 |
| `windows/runner/player_bridge.cpp` | Pastas, miniaturas e tela acesa no Windows |
| `android/.../PlayerBridge.kt` | Arquivos, legendas antigas, brilho e volume no Android |
| `windows/runner/media_snapshot.cpp` | Lê o que está tocando no Windows |
| `android/.../MediaWatcherService.kt` | Lê o que está tocando no Android |

- Cada dado é um registro com horário de edição. Ao sincronizar ou importar, vale o mais recente.
- A sincronização é direta entre os aparelhos, cifrada com uma chave derivada do usuário e da senha.
- Os textos são escritos em português, dentro de `tr('...')`. O inglês e o espanhol ficam em `lib/core/words.dart`, e um teste acusa o que faltar.
- Os dados do TMDB se renovam sozinhos antes de 6 meses, como os termos exigem. Os termos também proíbem uso com IA.

## Desenvolver

```
flutter test
dart run tool/fake_tmdb.dart     # servidor fictício, para usar sem chave
flutter build windows --release
flutter build apk --release --target-platform android-arm64
flutter build apk --release --target-platform android-arm64 -P deteccao=true   # com a detecção, pelo cabo
```

O percurso completo de teste está em `integration_test/app_test.dart` e o do reprodutor em `integration_test/player_test.dart` (Android) e `player_windows_test.dart`, com as instruções no topo.
O APK é assinado com a chave de depuração deste PC. Para atualizar o app sem desinstalar, compile sempre no mesmo PC ou configure uma chave própria.

## Créditos

This product uses the TMDB API but is not endorsed or certified by TMDB.

Disponibilidade nos streamings: JustWatch, via TMDB. Entradas e saídas do catálogo: Streaming Availability API, da Movie of the Night.

Tradução de legendas: modelo inglês-português do [Firefox Translations](https://github.com/mozilla/translations), da Mozilla, em MPL 2.0.

Reprodutor: [media_kit](https://github.com/media-kit/media-kit) (MIT), [mpv](https://mpv.io) e [FFmpeg](https://ffmpeg.org). No APK, os dois últimos vêm em LGPL 3, [compilados pelo projeto media-kit](https://github.com/media-kit/libmpv-android-video-build/releases/tag/v1.1.6). Os textos das licenças estão em `packages/media_kit_libs_android_video/LICENSE` e dentro do APK. No Windows, o motor é em GPL e não faz parte deste repositório: a compilação o baixa.
