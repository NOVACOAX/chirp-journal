/// The on-device AI models Chirp downloads, and which phones can run them.
library;

/// Light: Whistle, Mirage and the embedding model (dictation, smart search).
/// Nib: Light plus the chat model.
enum AiTier { light, nib }

class AiModel {
  const AiModel({
    required this.id,
    required this.fileName,
    required this.url,
    required this.sha256,
    required this.bytes,
    required this.licence,
    required this.tier,
    this.needsCactus = false,
  });

  /// `chat`, `embed`, `whistle` or `mirage`.
  final String id;
  final String fileName;

  /// Hugging Face URL pinned to a commit.
  final String url;
  final String sha256;
  final int bytes;
  final String licence;

  /// The smallest tier that needs it.
  final AiTier tier;

  /// Runs on the Cactus engine (Whistle, Mirage), which some phones can't
  /// load (iOS before 27.2).
  final bool needsCactus;
}

const _hf = 'https://huggingface.co';

const aiModels = <AiModel>[
  AiModel(
    id: 'whistle',
    fileName: 'whistle.cact',
    url:
        '$_hf/Cactus-Compute/whistle/resolve/'
        '88cb00eeb8928ddbcd410b491584f938ba030b07/whistle.cact',
    sha256: 'b6e02f048568ac5d01a2042556c658061e699acbc0aa2a1439f52f3d461dffeb',
    bytes: 16919407,
    licence: 'Apache-2.0',
    tier: AiTier.light,
    needsCactus: true,
  ),
  AiModel(
    id: 'mirage',
    fileName: 'mirage.cact',
    url:
        '$_hf/Cactus-Compute/mirage/resolve/'
        '3d03cee88c0acbe4e71b94b567ab14e6e55f40c9/mirage.cact',
    sha256: '4249a0f7515272ff76b9414bec17d7e7daf84b15b66c7fb4f17fce1e66f9f237',
    bytes: 21611043,
    licence: 'Apache-2.0',
    tier: AiTier.light,
    needsCactus: true,
  ),
  AiModel(
    id: 'embed',
    fileName: 'multilingual-e5-small-q8_0.gguf',
    url:
        '$_hf/TwinSunsLLC/multilingual-e5-small-gguf/resolve/'
        'b6cac9615d4ecce28d7f22539b7322d695fc2886/'
        'multilingual-e5-small-q8_0.gguf',
    sha256: 'e011debc1208e31bf7b6aebee2d9fc8bd2ca11694a77ed66ac9d0c9d0a877c93',
    bytes: 132439008,
    licence: 'MIT',
    tier: AiTier.light,
  ),
  AiModel(
    id: 'chat',
    fileName: 'Qwen3-1.7B-IQ4_XS.gguf',
    url:
        '$_hf/unsloth/Qwen3-1.7B-GGUF/resolve/'
        'd7f544eead698dbd1f15126ef60b45a1e1933222/Qwen3-1.7B-IQ4_XS.gguf',
    sha256: 'a02e41d3208e97a7cb224297e8d3abb22e5bb8d664362c6be4f48948a3797eec',
    bytes: 1010383424,
    licence: 'Apache-2.0',
    tier: AiTier.nib,
  ),
];

AiModel aiModel(String id) => aiModels.firstWhere((m) => m.id == id);

/// The models [tier] needs on a phone where the Cactus engine can
/// ([cactusOk]) or can't run.
List<AiModel> tierModels(AiTier tier, {bool cactusOk = true}) => [
  for (final m in aiModels)
    if (m.tier.index <= tier.index && (cactusOk || !m.needsCactus)) m,
];

int tierBytes(AiTier tier, {bool cactusOk = true}) =>
    tierModels(tier, cactusOk: cactusOk).fold(0, (sum, m) => sum + m.bytes);

enum TierSupport { ok, needsArm64, needsRam, needsStorage }

/// Total memory a phone sold with 6 GB (or 4 GB) reports: the kernel keeps
/// some back, so a 6 GB phone shows about 5.6 GB.
const nibRamBytes = 5200 * 1000 * 1000;
const lightRamBytes = 3400 * 1000 * 1000;

/// Whether a phone can run [tier]. [arm64] means 64-bit ARM with the dot
/// product instructions the native library is built for.
/// [downloadedBytes] is what's already on the phone for this tier.
TierSupport tierSupport(
  AiTier tier, {
  required int ramBytes,
  required bool arm64,
  required int freeBytes,
  int downloadedBytes = 0,
  bool cactusOk = true,
}) {
  if (!arm64) return TierSupport.needsArm64;
  if (ramBytes < (tier == AiTier.nib ? nibRamBytes : lightRamBytes)) {
    return TierSupport.needsRam;
  }
  if (freeBytes + downloadedBytes < tierBytes(tier, cactusOk: cactusOk)) {
    return TierSupport.needsStorage;
  }
  return TierSupport.ok;
}

/// "1.2 GB", "150 MB".
String sizeLabel(int bytes) => bytes >= 1000 * 1000 * 1000
    ? '${(bytes / 1e9).toStringAsFixed(1)} GB'
    : '${(bytes / 1e6).round()} MB';

/// One plain sentence on why a phone can't run [tier].
String? supportReason(TierSupport s, AiTier tier, int bytes) => switch (s) {
  TierSupport.ok => null,
  TierSupport.needsRam =>
    tier == AiTier.nib ? 'Needs 6 GB of memory' : 'Needs 4 GB of memory',
  TierSupport.needsArm64 => "This phone's processor can't run it",
  TierSupport.needsStorage => 'Needs ${sizeLabel(bytes)} of free space',
};
