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
      csrfToken: "csrf-token",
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

  it("resolves a group PUID once across snapshot pages", async () => {
    const fetchMock = vi
      .fn()
      .mockResolvedValueOnce(jsonResponse({ data: { group: { id: "gid" } } }))
      .mockResolvedValueOnce(
        jsonResponse({
          data: {
            samples: {
              nodes: [{ puid: "one" }],
              pageInfo: { hasNextPage: true, endCursor: "next" },
              totalCount: 2,
            },
          },
        }),
      )
      .mockResolvedValueOnce(
        jsonResponse({
          data: {
            samples: {
              nodes: [{ puid: "two" }],
              pageInfo: { hasNextPage: false, endCursor: null },
              totalCount: 2,
            },
          },
        }),
      );
    vi.stubGlobal("fetch", fetchMock);

    await snapshotSamplesByFilter({
      graphqlUrl: "/graphql",
      groupPuid: "group-puid",
      pageSize: 1,
    });

    expect(fetchMock).toHaveBeenCalledTimes(3);
    expect(
      fetchMock.mock.calls.filter(
        ([, options]) =>
          JSON.parse(options.body).operationName === "GroupByPuid",
      ),
    ).toHaveLength(1);
  });

  it("rejects page sizes above the GraphQL maximum", async () => {
    await expect(
      snapshotSamplesByFilter({
        graphqlUrl: "/graphql",
        groupId: "gid",
        pageSize: 101,
      }),
    ).rejects.toThrow("must not exceed 100");
  });

  it("aborts snapshots that exceed the configured cap", async () => {
    const fetchMock = vi.fn().mockResolvedValue(
      jsonResponse({
        data: {
          samples: {
            nodes: [{ puid: "one" }],
            pageInfo: { hasNextPage: false, endCursor: null },
            totalCount: 2,
          },
        },
      }),
    );
    vi.stubGlobal("fetch", fetchMock);

    await expect(
      snapshotSamplesByFilter({
        graphqlUrl: "/graphql",
        groupId: "gid",
        maxSamples: 1,
      }),
    ).rejects.toThrow("exceeding the maximum of 1");
  });

  it("rejects a non-positive-integer snapshot cap", async () => {
    await expect(
      snapshotSamplesByFilter({
        graphqlUrl: "/graphql",
        groupId: "gid",
        maxSamples: 0,
      }),
    ).rejects.toThrow("Snapshot sample cap must be a positive integer.");
  });

  it("rejects an invalid totalCount on the first page", async () => {
    const fetchMock = vi.fn().mockResolvedValue(
      jsonResponse({
        data: {
          samples: {
            nodes: [],
            pageInfo: { hasNextPage: false, endCursor: null },
            totalCount: -1,
          },
        },
      }),
    );
    vi.stubGlobal("fetch", fetchMock);

    await expect(
      snapshotSamplesByFilter({ graphqlUrl: "/graphql", groupId: "gid" }),
    ).rejects.toThrow("GraphQL response included an invalid total count.");
  });

  it("aborts when accumulated samples exceed the cap without totalCount flagging it first", async () => {
    const fetchMock = vi
      .fn()
      .mockResolvedValueOnce(
        jsonResponse({
          data: {
            samples: {
              nodes: [{ puid: "one" }, { puid: "two" }],
              pageInfo: { hasNextPage: true, endCursor: "cursor_1" },
              totalCount: 2,
            },
          },
        }),
      )
      .mockResolvedValueOnce(
        jsonResponse({
          data: {
            samples: {
              nodes: [{ puid: "three" }],
              pageInfo: { hasNextPage: false, endCursor: null },
              totalCount: 2,
            },
          },
        }),
      );
    vi.stubGlobal("fetch", fetchMock);

    await expect(
      snapshotSamplesByFilter({
        graphqlUrl: "/graphql",
        groupId: "gid",
        pageSize: 2,
        maxSamples: 2,
      }),
    ).rejects.toThrow("Snapshot exceeds the maximum of 2 samples.");
  });

  it("rejects a response with invalid pageInfo", async () => {
    const fetchMock = vi.fn().mockResolvedValue(
      jsonResponse({
        data: {
          samples: {
            nodes: [],
            pageInfo: { hasNextPage: "yes" },
            totalCount: 0,
          },
        },
      }),
    );
    vi.stubGlobal("fetch", fetchMock);

    await expect(
      snapshotSamplesByFilter({ graphqlUrl: "/graphql", groupId: "gid" }),
    ).rejects.toThrow("GraphQL response included invalid pageInfo.");
  });

  it.each([
    [{ hasNextPage: true, endCursor: null }, "invalid or repeated"],
    [{ hasNextPage: true, endCursor: "cursor_1" }, "invalid or repeated"],
  ])("rejects malformed pagination cursors", async (pageInfo, message) => {
    const fetchMock = vi
      .fn()
      .mockResolvedValueOnce(
        jsonResponse({
          data: {
            samples: {
              nodes: [],
              pageInfo: { hasNextPage: true, endCursor: "cursor_1" },
              totalCount: 0,
            },
          },
        }),
      )
      .mockResolvedValueOnce(
        jsonResponse({
          data: {
            samples: {
              nodes: [],
              pageInfo,
              totalCount: 0,
            },
          },
        }),
      );
    vi.stubGlobal("fetch", fetchMock);

    await expect(
      snapshotSamplesByFilter({ graphqlUrl: "/graphql", groupId: "gid" }),
    ).rejects.toThrow(message);
  });

  it("rejects a pagination cursor repeated from an older page", async () => {
    const fetchMock = vi
      .fn()
      .mockResolvedValueOnce(
        jsonResponse({
          data: {
            samples: {
              nodes: [],
              pageInfo: { hasNextPage: true, endCursor: "cursor_1" },
              totalCount: 0,
            },
          },
        }),
      )
      .mockResolvedValueOnce(
        jsonResponse({
          data: {
            samples: {
              nodes: [],
              pageInfo: { hasNextPage: true, endCursor: "cursor_2" },
              totalCount: 0,
            },
          },
        }),
      )
      .mockResolvedValueOnce(
        jsonResponse({
          data: {
            samples: {
              nodes: [],
              pageInfo: { hasNextPage: true, endCursor: "cursor_1" },
              totalCount: 0,
            },
          },
        }),
      );
    vi.stubGlobal("fetch", fetchMock);

    await expect(
      snapshotSamplesByFilter({ graphqlUrl: "/graphql", groupId: "gid" }),
    ).rejects.toThrow("invalid or repeated");
    expect(fetchMock).toHaveBeenCalledTimes(3);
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
    expect(result).not.toHaveProperty("batchResults");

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
      .mockRejectedValueOnce(new Error())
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

  it("supports project IDs and PUIDs while filtering invalid and duplicate nodes", async () => {
    const connection = {
      nodes: [
        { puid: "INXT_SAM_1", metadata: null },
        { puid: "INXT_SAM_1", metadata: { country: "Canada" } },
        { puid: "", metadata: {} },
        { name: "missing puid" },
      ],
      pageInfo: { hasNextPage: false, endCursor: null },
      totalCount: 4,
    };
    const fetchMock = vi
      .fn()
      .mockResolvedValue(
        jsonResponse({ data: { project: { id: "pid", samples: connection } } }),
      );
    vi.stubGlobal("fetch", fetchMock);

    const byPuid = await snapshotSamplesByFilter({
      graphqlUrl: "/graphql",
      projectPuid: "INXT_PRJ_0001",
      pageSize: null,
      metadataKeys: null,
      onProgress: undefined,
      onRetry: undefined,
    });
    const byId = await snapshotSamplesByFilter({
      graphqlUrl: "/graphql",
      projectId: "gid://irida/Project/1",
      pageSize: 1,
      metadataKeys: [],
    });

    expect(byPuid.samples).toEqual([{ puid: "INXT_SAM_1", metadata: {} }]);
    expect(byId.matchedCount).toBe(1);
    expect(JSON.parse(fetchMock.mock.calls[0][1].body).operationName).toBe(
      "ProjectFilteredSamplesSnapshotByPuid",
    );
    expect(JSON.parse(fetchMock.mock.calls[1][1].body).operationName).toBe(
      "ProjectFilteredSamplesSnapshotById",
    );
  });

  it("validates snapshot and apply inputs", async () => {
    await expect(snapshotSamplesByFilter({})).rejects.toThrow(
      "Missing GraphQL endpoint",
    );
    await expect(
      snapshotSamplesByFilter({ graphqlUrl: "/graphql" }),
    ).rejects.toThrow("One of groupId");
    await expect(
      snapshotSamplesByFilter({
        graphqlUrl: "/graphql",
        groupId: "gid",
        pageSize: 0,
      }),
    ).rejects.toThrow("Page size");
    await expect(
      snapshotSamplesByFilter({
        graphqlUrl: "/graphql",
        groupId: "gid",
        metadataKeys: ["country", 1],
      }),
    ).rejects.toThrow("metadataKeys");
    await expect(
      applyBulkUpdateSampleMetadataBatches({
        graphqlUrl: "/graphql",
        projectId: "pid",
        metadata: [],
      }),
    ).rejects.toThrow("Metadata payload");
    await expect(
      applyBulkUpdateSampleMetadataBatches({
        graphqlUrl: "/graphql",
        projectId: "pid",
        metadata: {},
      }),
    ).rejects.toThrow("at least one sample");
    await expect(
      applyBulkUpdateSampleMetadataBatches({
        graphqlUrl: "/graphql",
        projectId: "pid",
        metadata: { sample: {} },
        batchSize: -1,
      }),
    ).rejects.toThrow("Batch size");
  });

  it("reports malformed and missing GraphQL responses", async () => {
    const fetchMock = vi
      .fn()
      .mockResolvedValueOnce(jsonResponse({}, { ok: false, status: 400 }))
      .mockResolvedValueOnce({
        ok: true,
        status: 200,
        json: async () => {
          throw new Error("bad json");
        },
      })
      .mockResolvedValueOnce(
        jsonResponse({ errors: [{ message: "GraphQL exploded" }] }),
      )
      .mockResolvedValueOnce(jsonResponse({ errors: [{}] }))
      .mockResolvedValueOnce(jsonResponse({ data: { group: null } }))
      .mockResolvedValueOnce(jsonResponse({ data: { project: null } }))
      .mockResolvedValueOnce(jsonResponse({ data: { project: null } }))
      .mockResolvedValueOnce(
        jsonResponse({ data: { project: { id: "pid", samples: null } } }),
      )
      .mockResolvedValueOnce(
        jsonResponse({
          data: { project: { id: "pid", samples: { nodes: null } } },
        }),
      );
    vi.stubGlobal("fetch", fetchMock);

    await expect(
      snapshotSamplesByFilter({ graphqlUrl: "/graphql", groupId: "gid" }),
    ).rejects.toThrow("(400)");
    await expect(
      snapshotSamplesByFilter({ graphqlUrl: "/graphql", groupId: "gid" }),
    ).rejects.toThrow("valid JSON");
    await expect(
      snapshotSamplesByFilter({ graphqlUrl: "/graphql", groupId: "gid" }),
    ).rejects.toThrow("GraphQL exploded");
    await expect(
      snapshotSamplesByFilter({ graphqlUrl: "/graphql", groupId: "gid" }),
    ).rejects.toThrow("GraphQL request failed");
    await expect(
      snapshotSamplesByFilter({ graphqlUrl: "/graphql", groupPuid: "missing" }),
    ).rejects.toThrow("Group not found");
    await expect(
      snapshotSamplesByFilter({
        graphqlUrl: "/graphql",
        projectPuid: "missing",
      }),
    ).rejects.toThrow("Project not found");
    await expect(
      snapshotSamplesByFilter({ graphqlUrl: "/graphql", projectId: "missing" }),
    ).rejects.toThrow("Project not found");
    await expect(
      snapshotSamplesByFilter({ graphqlUrl: "/graphql", projectId: "pid" }),
    ).rejects.toThrow("samples connection");
    await expect(
      snapshotSamplesByFilter({ graphqlUrl: "/graphql", projectId: "pid" }),
    ).rejects.toThrow("sample nodes");
  });

  it("handles all aggregate statuses and worker messages", async () => {
    const fetchMock = vi
      .fn()
      .mockResolvedValueOnce(
        jsonResponse({
          data: { bulkUpdateSampleMetadata: { overallStatus: "unsuccessful" } },
        }),
      )
      .mockResolvedValueOnce(jsonResponse({ data: {} }));
    vi.stubGlobal("fetch", fetchMock);

    const unsuccessful = await applyBulkUpdateSampleMetadataBatches({
      graphqlUrl: "/graphql",
      groupId: "gid",
      metadata: { one: {} },
    });
    const noStatus = await applyBulkUpdateSampleMetadataBatches({
      graphqlUrl: "/graphql",
      groupId: "gid",
      metadata: { two: {} },
      batchSize: null,
      onProgress: undefined,
      onRetry: undefined,
    });
    expect(unsuccessful.overallStatus).toBe("unsuccessful");
    expect(noStatus.overallStatus).toBe("unsuccessful");

    const messages = [];
    const worker = self.onmessage;
    self.postMessage = (message) => messages.push(message);
    vi.stubGlobal(
      "fetch",
      vi.fn().mockResolvedValue(
        jsonResponse({
          data: {
            samples: {
              nodes: [],
              pageInfo: { hasNextPage: false },
              totalCount: 0,
            },
          },
        }),
      ),
    );
    await worker({
      data: { type: "snapshot", graphql_url: "/graphql", group_id: "gid" },
    });
    vi.stubGlobal(
      "fetch",
      vi
        .fn()
        .mockResolvedValueOnce(jsonResponse({}, { ok: false, status: 500 }))
        .mockResolvedValueOnce(
          jsonResponse({
            data: {
              samples: {
                nodes: [{ puid: "retry_sample" }],
                pageInfo: { hasNextPage: false },
                totalCount: 1,
              },
            },
          }),
        ),
    );
    await worker({
      data: { type: "snapshot", graphql_url: "/graphql", group_id: "gid" },
    });
    vi.stubGlobal(
      "fetch",
      vi.fn().mockResolvedValue(
        jsonResponse({
          data: {
            bulkUpdateSampleMetadata: {
              overallStatus: "successful",
              status: {},
              errors: [],
            },
          },
        }),
      ),
    );
    await worker({
      data: {
        type: "apply",
        graphql_url: "/graphql",
        group_id: "gid",
        metadata: { one: {} },
      },
    });
    vi.stubGlobal(
      "fetch",
      vi
        .fn()
        .mockResolvedValueOnce(jsonResponse({}, { ok: false, status: 500 }))
        .mockResolvedValueOnce(
          jsonResponse({
            data: {
              bulkUpdateSampleMetadata: {
                overallStatus: "successful",
                status: {},
                errors: [],
              },
            },
          }),
        ),
    );
    await worker({
      data: {
        type: "apply",
        graphql_url: "/graphql",
        group_id: "gid",
        metadata: { retry: {} },
      },
    });
    await worker({ data: { type: "unknown" } });
    await worker({
      data: {
        type: "apply",
        graphql_url: null,
        group_id: "gid",
        metadata: { one: {} },
      },
    });
    await worker({});

    expect(messages.some(({ type }) => type === "snapshot_done")).toBe(true);
    expect(messages).toContainEqual({
      type: "error",
      message: "Unsupported worker message type.",
    });
    expect(messages).toContainEqual({
      type: "error",
      message: "Missing GraphQL endpoint for bulk metadata update.",
    });
  });
});
