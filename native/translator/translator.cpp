// Tradutor de legendas: roda os modelos do Firefox Translations (Marian, transformer
// com decodificador SSRU, pesos em 8 bits) no processador, sem mais nenhuma biblioteca.
// A divisão do texto em pedaços e as regras do português ficam no lado Dart.
#include <algorithm>
#include <cmath>
#include <cstdint>
#include <cstring>
#include <string>
#include <unordered_map>
#include <vector>

#if defined(__aarch64__)
#include <arm_neon.h>
#include <sys/auxv.h>
#elif defined(__x86_64__) || defined(_M_X64)
#include <emmintrin.h>
#endif

#if defined(_WIN32)
#define API extern "C" __declspec(dllexport)
#else
#define API extern "C" __attribute__((visibility("default"), used))
#endif

namespace {

// ---- Contas ----

#if defined(__aarch64__)
/// A maioria dos celulares desde 2018 soma quatro produtos por vez.
const bool fastDot = (getauxval(AT_HWCAP) & (1ul << 20)) != 0;  // HWCAP_ASIMDDP

__attribute__((target("dotprod"))) int32_t dotFast(const int8_t* a, const int8_t* b, int n) {
  int32x4_t s0 = vdupq_n_s32(0), s1 = s0;
  int i = 0;
  for (; i + 32 <= n; i += 32) {
    s0 = vdotq_s32(s0, vld1q_s8(a + i), vld1q_s8(b + i));
    s1 = vdotq_s32(s1, vld1q_s8(a + i + 16), vld1q_s8(b + i + 16));
  }
  int32_t sum = vaddvq_s32(vaddq_s32(s0, s1));
  for (; i < n; i++) sum += int32_t(a[i]) * b[i];
  return sum;
}
#endif

int32_t dot8(const int8_t* a, const int8_t* b, int n) {
  int i = 0;
  int32_t sum = 0;
#if defined(__aarch64__)
  if (fastDot) return dotFast(a, b, n);
  int32x4_t s = vdupq_n_s32(0);
  for (; i + 16 <= n; i += 16) {
    const int8x16_t x = vld1q_s8(a + i), y = vld1q_s8(b + i);
    int16x8_t m = vmull_s8(vget_low_s8(x), vget_low_s8(y));
    s = vpadalq_s16(s, m);
    m = vmull_high_s8(x, y);
    s = vpadalq_s16(s, m);
  }
  sum = vaddvq_s32(s);
#elif defined(__x86_64__) || defined(_M_X64)
  __m128i s = _mm_setzero_si128();
  const __m128i zero = _mm_setzero_si128();
  for (; i + 16 <= n; i += 16) {
    const __m128i x = _mm_loadu_si128(reinterpret_cast<const __m128i*>(a + i));
    const __m128i y = _mm_loadu_si128(reinterpret_cast<const __m128i*>(b + i));
    const __m128i xs = _mm_cmpgt_epi8(zero, x), ys = _mm_cmpgt_epi8(zero, y);
    s = _mm_add_epi32(s, _mm_madd_epi16(_mm_unpacklo_epi8(x, xs), _mm_unpacklo_epi8(y, ys)));
    s = _mm_add_epi32(s, _mm_madd_epi16(_mm_unpackhi_epi8(x, xs), _mm_unpackhi_epi8(y, ys)));
  }
  alignas(16) int32_t t[4];
  _mm_store_si128(reinterpret_cast<__m128i*>(t), s);
  sum = t[0] + t[1] + t[2] + t[3];
#endif
  for (; i < n; i++) sum += int32_t(a[i]) * b[i];
  return sum;
}

using Vec = std::vector<float>;

/// Uma camada: cada linha de [w] é uma saída, com [in] pesos.
struct Affine {
  const int8_t* w = nullptr;
  const float* bias = nullptr;
  int in = 0, out = 0;
  float qa = 1, unscale = 1;

  void run(const float* x, float* y, std::vector<int8_t>& q) const {
    q.resize(in);
    for (int i = 0; i < in; i++) {
      q[i] = int8_t(std::lrintf(std::min(127.f, std::max(-127.f, x[i] * qa))));
    }
    for (int o = 0; o < out; o++) {
      y[o] = float(dot8(q.data(), w + size_t(o) * in, in)) * unscale + (bias ? bias[o] : 0.f);
    }
  }
};

struct Norm {
  const float* scale = nullptr;
  const float* bias = nullptr;
  /// x = norma(x + soma)
  void add(float* x, const float* more, int n) const {
    float mean = 0, var = 0;
    for (int i = 0; i < n; i++) mean += (x[i] += more[i]);
    mean /= n;
    for (int i = 0; i < n; i++) var += (x[i] - mean) * (x[i] - mean);
    const float k = 1.f / std::sqrt(var / n + 1e-6f);
    for (int i = 0; i < n; i++) x[i] = (x[i] - mean) * k * scale[i] + bias[i];
  }
};

struct Attention {
  Affine q, k, v, o;
  Norm norm;
};
struct Feed {
  Affine a, b;
  Norm norm;
};
struct EncoderLayer {
  Attention self;
  Feed feed;
};
struct DecoderLayer {
  Affine gate, state;
  Norm norm;
  Attention cross;
  Feed feed;
};

struct Item {
  uint64_t type = 0, size = 0;
  int rows = 0, cols = 0;
  const uint8_t* data = nullptr;
};

struct Model {
  std::vector<uint8_t> file;
  std::unordered_map<std::string, Item> items;
  std::vector<EncoderLayer> enc;
  std::vector<DecoderLayer> dec;
  Affine out;
  int dim = 0, heads = 8, vocab = 0;
  float embScale = 0;
  bool ok = true;
  // Rascunhos reaproveitados.
  std::vector<int8_t> q8;
  Vec t1, t2;

  const Item* find(const std::string& name) {
    const auto it = items.find(name);
    if (it == items.end()) return nullptr;
    return &it->second;
  }
  const float* floats(const std::string& name, int n) {
    const Item* i = find(name);
    if (!i || i->type != 0x404 || i->rows * i->cols != n || i->size < size_t(n) * 4) {
      ok = false;
      return nullptr;
    }
    return reinterpret_cast<const float*>(i->data);
  }
  Affine affine(const std::string& w, const std::string& b) {
    Affine a;
    const Item* i = find(w);
    const float* qa = floats(w + "_QuantMultA", 1);
    if (!i || i->type != 0x4101 || !qa || i->size < size_t(i->rows) * i->cols + 4) {
      ok = false;
      return a;
    }
    a.w = reinterpret_cast<const int8_t*>(i->data);
    a.in = i->rows;
    a.out = i->cols;
    float qb;
    std::memcpy(&qb, i->data + size_t(i->rows) * i->cols, 4);
    a.qa = *qa;
    a.unscale = 1.f / (a.qa * qb);
    if (!b.empty()) a.bias = floats(b, a.out);
    return a;
  }
  Norm norm(const std::string& p) {
    return {floats(p + "_ln_scale", dim), floats(p + "_ln_bias", dim)};
  }
  Attention attention(const std::string& p) {
    return {affine(p + "_Wq", p + "_bq"), affine(p + "_Wk", p + "_bk"), affine(p + "_Wv", p + "_bv"),
            affine(p + "_Wo", p + "_bo"), norm(p + "_Wo")};
  }
  Feed feed(const std::string& p) {
    return {affine(p + "_W1", p + "_b1"), affine(p + "_W2", p + "_b2"), norm(p + "_ffn")};
  }

  bool parse();
  void embed(int id, int pos, float* y) const;
  void feedForward(const Feed& f, float* x);
  void attend(const Attention& a, float* x, const Vec& keys, const Vec& values, int n);
};

bool Model::parse() {
  size_t at = 0;
  const size_t total = file.size();
  auto u64 = [&](uint64_t& v) {
    if (total - at < 8) return false;
    std::memcpy(&v, file.data() + at, 8);
    at += 8;
    return true;
  };
  uint64_t version, count;
  if (!u64(version) || version != 1 || !u64(count) || count > 5000) return false;
  struct Head {
    uint64_t name, type, shape, size;
  };
  std::vector<Head> entries(count);
  for (auto& h : entries) {
    if (!u64(h.name) || !u64(h.type) || !u64(h.shape) || !u64(h.size)) return false;
  }
  std::vector<std::string> names;
  for (const auto& h : entries) {
    if (h.name == 0 || h.name > total - at) return false;
    names.emplace_back(reinterpret_cast<const char*>(file.data() + at), size_t(h.name - 1));
    at += size_t(h.name);
  }
  std::vector<Item> found(count);
  for (size_t i = 0; i < count; i++) {
    if (entries[i].shape > 4 || entries[i].shape * 4 > total - at) return false;
    int32_t s[4] = {1, 1, 1, 1};
    std::memcpy(s, file.data() + at, size_t(entries[i].shape) * 4);
    at += size_t(entries[i].shape) * 4;
    found[i].rows = entries[i].shape > 1 ? s[0] : 1;
    found[i].cols = entries[i].shape > 1 ? s[1] : s[0];
    if (found[i].rows < 0 || found[i].cols < 0) return false;
  }
  uint64_t gap;
  if (!u64(gap) || gap > total - at) return false;
  at += size_t(gap);
  for (size_t i = 0; i < count; i++) {
    if (entries[i].size > total - at) return false;
    found[i].type = entries[i].type;
    found[i].size = entries[i].size;
    found[i].data = file.data() + at;
    at += size_t(entries[i].size);
    items[names[i]] = found[i];
  }

  const Item* w = find("Wemb");
  if (!w || w->type != 0x4101 || w->size < size_t(w->rows) * w->cols + 4) return false;
  vocab = w->rows;
  dim = w->cols;
  if (dim % heads) return false;
  float qw;
  std::memcpy(&qw, w->data + size_t(vocab) * dim, 4);
  embScale = std::sqrt(float(dim)) / qw;
  out.w = reinterpret_cast<const int8_t*>(w->data);
  out.in = dim;
  out.out = vocab;
  out.bias = floats("decoder_ff_logit_out_b", vocab);
  if (const float* q = floats("none_QuantMultA", 1)) {
    out.qa = *q;
    out.unscale = 1.f / (*q * qw);
  }
  for (int l = 1; find("encoder_l" + std::to_string(l) + "_self_Wq"); l++) {
    const std::string p = "encoder_l" + std::to_string(l);
    enc.push_back({attention(p + "_self"), feed(p + "_ffn")});
  }
  for (int l = 1; find("decoder_l" + std::to_string(l) + "_rnn_W"); l++) {
    const std::string p = "decoder_l" + std::to_string(l);
    dec.push_back({affine(p + "_rnn_Wf", p + "_rnn_bf"), affine(p + "_rnn_W", ""),
                   norm(p + "_rnn_ffn"), attention(p + "_context"), feed(p + "_ffn")});
  }
  return ok && !enc.empty() && !dec.empty();
}

/// A palavra [id] na posição [pos]. Id negativo é o começo da frase.
void Model::embed(int id, int pos, float* y) const {
  const int half = dim / 2;
  for (int i = 0; i < half; i++) {
    const float v = pos / std::pow(10000.f, float(i) / half);
    y[i] = std::sin(v);
    y[half + i] = std::cos(v);
  }
  if (id < 0) return;
  const int8_t* row = out.w + size_t(id) * dim;
  for (int i = 0; i < dim; i++) y[i] += row[i] * embScale;
}

void Model::feedForward(const Feed& f, float* x) {
  t1.resize(f.a.out);
  t2.resize(dim);
  f.a.run(x, t1.data(), q8);
  for (float& v : t1) v = std::max(v, 0.f);
  f.b.run(t1.data(), t2.data(), q8);
  f.norm.add(x, t2.data(), dim);
}

/// Uma posição olhando para as [n] chaves e valores.
void Model::attend(const Attention& a, float* x, const Vec& keys, const Vec& values, int n) {
  const int k = dim / heads;
  const float scale = 1.f / std::sqrt(float(k));
  Vec q(dim), mix(dim, 0.f), w(n);
  a.q.run(x, q.data(), q8);
  for (int h = 0; h < heads; h++) {
    float top = -1e30f;
    for (int i = 0; i < n; i++) {
      const float* key = keys.data() + size_t(i) * dim + h * k;
      float s = 0;
      for (int j = 0; j < k; j++) s += q[h * k + j] * key[j];
      top = std::max(top, w[i] = s * scale);
    }
    float sum = 0;
    for (float& v : w) sum += (v = std::exp(v - top));
    for (int i = 0; i < n; i++) {
      const float p = w[i] / sum;
      const float* value = values.data() + size_t(i) * dim + h * k;
      for (int j = 0; j < k; j++) mix[h * k + j] += p * value[j];
    }
  }
  t2.resize(dim);
  a.o.run(mix.data(), t2.data(), q8);
  a.norm.add(x, t2.data(), dim);
}

struct Beam {
  std::vector<int> ids;
  float score = 0;  // soma dos logaritmos, com os descontos
  Vec state;
};

}  // namespace

/// Copia o arquivo do modelo. Nulo se não for um que saibamos rodar.
API void* nt_load(const uint8_t* bytes, int64_t size) {
  auto* m = new Model;
  m->file.assign(bytes, bytes + size);
  if (!m->parse()) {
    delete m;
    return nullptr;
  }
  return m;
}

API void nt_free(void* model) { delete static_cast<Model*>(model); }
API int32_t nt_vocab(void* model) { return static_cast<Model*>(model)->vocab; }

/// Traduz os pedaços [ids], terminados em 0. [bias] tem um ajuste por palavra do
/// vocabulário. Devolve quantos pedaços escreveu em [result].
API int32_t nt_translate(void* model, const int32_t* ids, int32_t n, const float* bias,
                         int32_t width, int32_t* result, int32_t room) {
  Model& m = *static_cast<Model*>(model);
  if (n <= 0) return 0;
  for (int i = 0; i < n; i++) {
    if (ids[i] < 0 || ids[i] >= m.vocab) return 0;
  }
  const int d = m.dim;
  Vec x(size_t(n) * d), keys(size_t(n) * d), values(size_t(n) * d);
  for (int i = 0; i < n; i++) m.embed(ids[i], i, &x[size_t(i) * d]);
  for (const auto& l : m.enc) {
    for (int i = 0; i < n; i++) {
      l.self.k.run(&x[size_t(i) * d], &keys[size_t(i) * d], m.q8);
      l.self.v.run(&x[size_t(i) * d], &values[size_t(i) * d], m.q8);
    }
    for (int i = 0; i < n; i++) {
      m.attend(l.self, &x[size_t(i) * d], keys, values, n);
      m.feedForward(l.feed, &x[size_t(i) * d]);
    }
  }
  const size_t layers = m.dec.size();
  std::vector<Vec> ks(layers, Vec(size_t(n) * d)), vs(layers, Vec(size_t(n) * d));
  for (size_t l = 0; l < layers; l++) {
    for (int i = 0; i < n; i++) {
      m.dec[l].cross.k.run(&x[size_t(i) * d], &ks[l][size_t(i) * d], m.q8);
      m.dec[l].cross.v.run(&x[size_t(i) * d], &vs[l][size_t(i) * d], m.q8);
    }
  }

  width = std::max(1, std::min(width, 8));
  const int limit = std::min<int>(room, n * 2 + 12);
  std::vector<Beam> beams(1);
  beams[0].state.assign(layers * d, 0.f);
  Beam best;
  float bestScore = -1e30f;
  Vec y(d), gate(d), cell(d), logits(m.vocab);
  struct Next {
    int beam, id;
    float score;
  };
  std::vector<Next> next;
  for (int step = 0; step <= limit && !beams.empty(); step++) {
    next.clear();
    for (size_t b = 0; b < beams.size(); b++) {
      Beam& beam = beams[b];
      m.embed(beam.ids.empty() ? -1 : beam.ids.back(), step, y.data());
      for (size_t l = 0; l < layers; l++) {
        const auto& layer = m.dec[l];
        layer.gate.run(y.data(), gate.data(), m.q8);
        layer.state.run(y.data(), cell.data(), m.q8);
        float* s = &beam.state[l * d];
        for (int i = 0; i < d; i++) {
          const float f = 1.f / (1.f + std::exp(-gate[i]));
          s[i] = f * s[i] + (1.f - f) * cell[i];
          cell[i] = std::max(s[i], 0.f);
        }
        layer.norm.add(y.data(), cell.data(), d);
        m.attend(layer.cross, y.data(), ks[l], vs[l], n);
        m.feedForward(layer.feed, y.data());
      }
      m.out.run(y.data(), logits.data(), m.q8);
      logits[1] = -1e9f;  // <unk>
      const float top = *std::max_element(logits.begin(), logits.end());
      float sum = 0;
      for (const float v : logits) {
        if (v > top - 20) sum += std::exp(v - top);
      }
      const float base = beam.score - top - std::log(sum);
      // Os melhores deste feixe, já com o ajuste de cada palavra.
      const size_t from = next.size();
      for (int i = 0; i < m.vocab; i++) {
        const float s = base + logits[i] + (bias ? bias[i] : 0.f);
        if (next.size() - from < size_t(width)) {
          next.push_back({int(b), i, s});
        } else if (s > next.back().score) {
          next.back() = {int(b), i, s};
        } else {
          continue;
        }
        for (size_t k = next.size() - 1; k > from && next[k].score > next[k - 1].score; k--) {
          std::swap(next[k], next[k - 1]);
        }
      }
    }
    std::sort(next.begin(), next.end(), [](const Next& a, const Next& b) { return a.score > b.score; });
    std::vector<Beam> grown;
    for (const Next& c : next) {
      if (int(grown.size()) >= width) break;
      const float rate = c.score / float(step + 1);
      if (c.id == 0 || step == limit) {
        if (rate > bestScore) {
          bestScore = rate;
          best = beams[c.beam];
        }
        // O melhor já terminou: o resto só poderia piorar.
        if (grown.empty()) break;
        continue;
      }
      Beam g = beams[c.beam];
      g.ids.push_back(c.id);
      g.score = c.score;
      grown.push_back(std::move(g));
    }
    beams = std::move(grown);
  }
  const int size = std::min<int>(room, int(best.ids.size()));
  std::copy_n(best.ids.begin(), size, result);
  return size;
}
