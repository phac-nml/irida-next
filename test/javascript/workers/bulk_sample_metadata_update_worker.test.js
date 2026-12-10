import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import {
  applyBulkUpdateSampleMetadataBatches,
  snapshotSamplesByFilter,
} from "../../../app/javascript/workers/bulk_sample_metadata_update_worker.js";

function jsonResponse(payload, { ok = true, status = 200 } = {}) {
  return { ok, status, json: async () => payload };
}

describe("bulk_sample_metadata_update_worker foundation", () => {
  beforeEach(() => {
    vi.restoreAllMocks();
  });

  afterEach(() => {
    vi.useRealTimers();
  });

  it("snapshots group-filtered samples across pages and reports progress", async () => {
    const fetchMock = vi
      .fn()
      .mockResolvedValueOnce(
        jsonResponse({
          data: {
            samples: {
              nodes: [
                { puid: "INXT_SAM_1", metadata: { country: "Canada" } },
                { puid: "INXT_SAM_2", metadata: { country: "France" } },
              ],
              pageInfo: { hasNextPage: true, endCursor: "cursor_1" },
              totalCount: 3,
            },
          },
        }),
      )
      .mockResolvedValueOnce(
        jsonResponse({
          data: {
            samples: {
              nodes: [{ puid: "INXT_SAM_3", metadata: { country: "Japan" } }],
              pageInfo: { hasNextPage: false, endCursor: null },
              totalCount: 3,
            },
          },
        }),
      );
    vi.stubGlobal("fetch", fetchMock);

    const progress = [];
    const result = await snapshotSamplesByFilter({
      graphqlUrl: "/graphql",
      groupId: "gid://irida/Group/group_1",
      filter: { name_or_puid_i_cont: "INXT" },
      pageSize: 2,
      metadataKeys: ["country"],
      onProgress: (update) => progress.push(update),
    });

    expect(result.totalCount).toBe(3);
    expect(result.matchedCount).toBe(3);
    expect(result.samples.map((sample) => sample.puid)).toEqual([
      "INXT_SAM_1",
      "INXT_SAM_2",
      "INXT_SAM_3",
    ]);

    expect(progress).toEqual([
      { phase: "snapshot", current: 2, total: 3 },
      { phase: "snapshot", current: 3, total: 3 },
    ]);

    const firstRequest = JSON.parse(fetchMock.mock.calls[0][1].body);
    const secondRequest = JSON.parse(fetchMock.mock.calls[1][1].body);

    expect(firstRequest.operationName).toBe("GroupFilteredSamplesSnapshot");
    expect(firstRequest.variables.filter).toEqual({
      name_or_puid_i_cont: "INXT",
    });
    expect(firstRequest.variables.after).toBe(null);
    expect(secondRequest.variables.after).toBe("cursor_1");
  });

  it("resolves group ID from PUID before paginated snapshot query", async () => {
    const fetchMock = vi
      .fn()
      .mockResolvedValueOnce(
        jsonResponse({
          data: { group: { id: "gid://irida/Group/group_1" } },
        }),
      )
      .mockResolvedValueOnce(
        jsonResponse({
          data: {
            samples: {
              nodes: [],
              pageInfo: { hasNextPage: false, endCursor: null },
              totalCount: 0,
            },
          },
        }),
      );
    vi.stubGlobal("fetch", fetchMock);

    const result = await snapshotSamplesByFilter({
      graphqlUrl: "/graphql",
      groupPuid: "INXT_GRP_0001",
    });

    expect(result.totalCount).toBe(0);
    expect(result.samples).toEqual([]);
    expect(fetchMock).toHaveBeenCalledTimes(2);

    const groupLookupRequest = JSON.parse(fetchMock.mock.calls[0][1].body);
    const snapshotRequest = JSON.parse(fetchMock.mock.calls[1][1].body);

    expect(groupLookupRequest.operationName).toBe("GroupByPuid");
    expect(snapshotRequest.variables.groupId).toBe("gid://irida/Group/group_1");
  });

  it("applies metadata in batches and aggregates status + errors", async () => {
    const metadata = Object.fromEntries(
      Array.from({ length: 101 }, (_, index) => [
        `INXT_SAM_${index + 1}`,
        { country: "Canada" },
      ]),
    );

    const fetchMock = vi
      .fn()
      .mockResolvedValueOnce(
        jsonResponse({
          data: {
            bulkUpdateSampleMetadata: {
              overallStatus: "successful",
              status: {
                INXT_SAM_1: { added: ["country"] },
              },
              errors: [],
            },
          },
        }),
      )
      .mockResolvedValueOnce(
        jsonResponse({
          data: {
            bulkUpdateSampleMetadata: {
              overallStatus: "successful with errors",
              status: {
                INXT_SAM_101: { not_found: ["country"] },
              },
              errors: [{ path: ["sample"], message: "Sample not found" }],
            },
          },
        }),
      );
    vi.stubGlobal("fetch", fetchMock);

    const progress = [];
    const result = await applyBulkUpdateSampleMetadataBatches({
      graphqlUrl: "/graphql",
      projectPuid: "INXT_PRJ_0001",
      metadata,
      batchSize: 100,
      onProgress: (update) => progress.push(update),
    });

    expect(fetchMock).toHaveBeenCalledTimes(2);
    expect(result.overallStatus).toBe("successful with errors");
    expect(result.status.INXT_SAM_1).toEqual({ added: ["country"] });
    expect(result.status.INXT_SAM_101).toEqual({ not_found: ["country"] });
    expect(result.errors).toEqual([
      { path: ["sample"], message: "Sample not found" },
    ]);

    expect(progress.map(({ current, total }) => ({ current, total }))).toEqual([
      { current: 100, total: 101 },
      { current: 101, total: 101 },
    ]);

    const firstRequest = JSON.parse(fetchMock.mock.calls[0][1].body);
    const secondRequest = JSON.parse(fetchMock.mock.calls[1][1].body);
    expect(Object.keys(firstRequest.variables.metadata)).toHaveLength(100);
    expect(Object.keys(secondRequest.variables.metadata)).toHaveLength(1);
  });

  it("retries transient apply failures and continues", async () => {
    vi.useFakeTimers();
    const retries = [];

    const fetchMock = vi
      .fn()
      .mockRejectedValueOnce(new Error("offline"))
      .mockResolvedValueOnce(
        jsonResponse({
          data: {
            bulkUpdateSampleMetadata: {
              overallStatus: "successful",
              status: { INXT_SAM_1: { added: ["country"] } },
              errors: [],
            },
          },
        }),
      );
    vi.stubGlobal("fetch", fetchMock);

    const applyPromise = applyBulkUpdateSampleMetadataBatches({
      graphqlUrl: "/graphql",
      projectPuid: "INXT_PRJ_0001",
      metadata: { INXT_SAM_1: { country: "Canada" } },
      onRetry: (retry) => retries.push(retry),
    });

    await vi.runAllTimersAsync();
    const result = await applyPromise;

    expect(fetchMock).toHaveBeenCalledTimes(2);
    expect(result.overallStatus).toBe("successful");
    expect(retries).toEqual([
      { current: 0, total: 1, attempt: 1, maxAttempts: 3 },
    ]);
  });

  it("fails after exhausting retryable apply errors", async () => {
    vi.useFakeTimers();
    const retries = [];

    const fetchMock = vi
      .fn()
      .mockResolvedValue(jsonResponse({}, { ok: false, status: 429 }));
    vi.stubGlobal("fetch", fetchMock);

    const applyPromise = applyBulkUpdateSampleMetadataBatches({
      graphqlUrl: "/graphql",
      projectPuid: "INXT_PRJ_0001",
      metadata: { INXT_SAM_1: { country: "Canada" } },
      onRetry: (retry) => retries.push(retry),
    });
    const expectedRejection = expect(applyPromise).rejects.toThrow(
      "GraphQL request failed (429).",
    );

    await vi.runAllTimersAsync();
    await expectedRejection;

    expect(fetchMock).toHaveBeenCalledTimes(4);
    expect(retries).toHaveLength(3);
  });
});
