export const minimumConfidence = 0.5;

const aliases = new Map([['cell phone', 'phone'], ['tv', 'television']]);

export function suggestedName(detections) {
  const labels = new Map();
  for (const {class: label, score, bbox} of detections) {
    if (typeof label !== 'string' || score < minimumConfidence || !Number.isFinite(score) || !bbox) continue;
    const name = aliases.get(label) ?? label;
    const significance = score * Math.sqrt(Math.max(0, bbox[2] * bbox[3]));
    if (significance > (labels.get(name) ?? 0)) labels.set(name, significance);
  }
  return [...labels].sort((a, b) => b[1] - a[1]).slice(0, 2)
    .map(([label]) => label.toLowerCase().replace(/[^a-z0-9]+/g, '-').replace(/^-|-$/g, ''))
    .filter(Boolean).join('-and-') || 'image';
}
