import assert from "node:assert/strict";
import { log } from "node:console";
import { performance } from "node:perf_hooks";
import { env } from "node:process";

const sampleCounts = (env.SAMPLE_COUNTS || "1000,5000,10000")
  .split(",")
  .map(Number);
const runs = Number(env.BENCHMARK_RUNS || 3);
if (!Number.isInteger(runs) || runs <= 0) {
  throw new RangeError("BENCHMARK_RUNS must be a positive integer");
}
const requiredColumns = ["required_1", "required_2", "required_3"];
const metadataColumn = "metadata_1";

function createSamplesheet(sampleCount) {
  const attributes = {};
  const sampleIds = [];

  for (let index = 0; index < sampleCount; index++) {
    const sampleId = `sample-${index}`;
    sampleIds.push(sampleId);
    attributes[sampleId] = {
      samplesheet_params: {
        sample: `SAMPLE-${index}`,
        required_1: index % 10 === 0 ? "" : `value-${index}`,
        required_2: `value-${index}`,
        required_3: `value-${index}`,
        metadata_1: "",
        metadata_2: "",
        metadata_3: "",
        metadata_4: "",
      },
    };
  }

  return { attributes, sampleIds };
}

function validateDataBefore(attributes, sampleIds) {
  const missingData = {};

  requiredColumns.forEach((requiredColumn) => {
    for (let index = 0; index < Object.keys(attributes).length; index++) {
      const sampleId = sampleIds[index];
      if (!attributes[sampleId].samplesheet_params[requiredColumn]) {
        const sample = attributes[sampleId].samplesheet_params.sample;
        if (sample in missingData) {
          missingData[sample].push(requiredColumn);
        } else {
          missingData[sample] = [requiredColumn];
        }
      }
    }
  });

  return missingData;
}

function validateDataAfter(attributes, sampleIds) {
  const missingData = {};

  requiredColumns.forEach((requiredColumn) => {
    sampleIds.forEach((sampleId) => {
      if (!attributes[sampleId].samplesheet_params[requiredColumn]) {
        const sample = attributes[sampleId].samplesheet_params.sample;
        (missingData[sample] ||= []).push(requiredColumn);
      }
    });
  });

  return missingData;
}

function cloneAndMerge(target, source) {
  const result = {};
  Object.entries(target).forEach(([key, value]) => {
    result[key] =
      value && typeof value === "object" ? cloneAndMerge(value, {}) : value;
  });

  Object.entries(source).forEach(([key, value]) => {
    if (
      value &&
      typeof value === "object" &&
      target[key] &&
      typeof target[key] === "object"
    ) {
      result[key] = cloneAndMerge(target[key], value);
    } else {
      result[key] =
        value && typeof value === "object" ? cloneAndMerge(value, {}) : value;
    }
  });

  return result;
}

function createMetadata(sampleIds) {
  return Object.fromEntries(
    sampleIds.map((sampleId, index) => [
      sampleId,
      { samplesheet_params: { [metadataColumn]: `metadata-${index}` } },
    ]),
  );
}

function updateMetadataBefore(attributes, metadata) {
  return cloneAndMerge(attributes, metadata);
}

function updateMetadataAfter(attributes, metadata) {
  Object.entries(metadata).forEach(([sampleId, { samplesheet_params }]) => {
    Object.assign(attributes[sampleId].samplesheet_params, samplesheet_params);
  });

  return attributes;
}

function median(values) {
  const sorted = [...values].sort((a, b) => a - b);
  const lower = sorted[Math.floor((sorted.length - 1) / 2)];
  const upper = sorted[Math.floor(sorted.length / 2)];
  return (lower + upper) / 2;
}

function measure(setup, iterations) {
  const durations = [];

  for (let index = 0; index < iterations; index++) {
    const { run, expected } = setup();
    const started = performance.now();
    const result = run();
    durations.push(performance.now() - started);
    assert.deepEqual(result, expected);
  }

  return median(durations);
}

for (const sampleCount of sampleCounts) {
  const { attributes, sampleIds } = createSamplesheet(sampleCount);
  const metadata = createMetadata(sampleIds);
  const missingDataBefore = validateDataBefore(attributes, sampleIds);

  const expectedMetadata = updateMetadataBefore(attributes, metadata);
  const expectedParams = expectedMetadata[sampleIds[0]].samplesheet_params;

  const validationBefore = measure(
    () => ({
      run: () => validateDataBefore(attributes, sampleIds),
      expected: missingDataBefore,
    }),
    runs,
  );
  const validationAfter = measure(
    () => ({
      run: () => validateDataAfter(attributes, sampleIds),
      expected: missingDataBefore,
    }),
    runs,
  );
  const metadataBefore = measure(() => {
    const state = createSamplesheet(sampleCount).attributes;
    return {
      run: () => updateMetadataBefore(state, metadata),
      expected: expectedMetadata,
    };
  }, runs);
  const metadataAfter = measure(() => {
    const state = createSamplesheet(sampleCount).attributes;
    return {
      run: () => updateMetadataAfter(state, metadata),
      expected: expectedMetadata,
    };
  }, runs);

  assert.equal(expectedParams[metadataColumn], "metadata-0");
  log(
    `${sampleCount} samples | validate old ${validationBefore.toFixed(2)} ms, new ${validationAfter.toFixed(2)} ms | metadata old ${metadataBefore.toFixed(2)} ms, new ${metadataAfter.toFixed(2)} ms (median of ${runs})`,
  );
}
