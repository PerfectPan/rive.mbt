export function previewSamples(featured, legacy) {
  const featuredSamples = (Array.isArray(featured) ? featured : []).map((sample) => ({
    id: sample.id,
    title: sample.name,
    name: sample.id + ".riv",
    topic: sample.topic,
    bytes: sample.bytes,
    featured: true,
  }));
  const legacySamples = Array.isArray(legacy) ? legacy.slice() : [];
  return {
    featured: featuredSamples,
    legacy: legacySamples,
    all: [...featuredSamples, ...legacySamples],
  };
}
