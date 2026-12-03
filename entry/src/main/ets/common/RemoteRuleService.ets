import { ComicSourceRule, LanguageInfo, CoverAccuracyIndex, CoverDiscoveryRuleIndex } from '../model/ComicModels';
import { HttpClient } from './HttpClient';
import { isValidPublicRule } from './RuleValidator';

export const DEFAULT_REMOTE_RULE_URL: string = 'https://raw.githubusercontent.com/liyan-lucky/ComicReader_Rules/main/generated/update_manifest.json';

// GitHub Raw is the canonical origin, but mobile carriers and hotel Wi-Fi can
// intermittently block or stall it.  The two jsDelivr edge hostnames are
// deterministic mirrors of the same public GitHub path and are only used
// after the canonical URL fails.
export function getRemoteUrlCandidates(url: string): string[] {
  const source = url.trim();
  const result: string[] = [source];
  const rawPrefix = 'https://raw.githubusercontent.com/';
  if (!source.toLowerCase().startsWith(rawPrefix)) return result;
  const parts = source.substring(rawPrefix.length).split('/');
  if (parts.length < 4 || parts[0].length === 0 || parts[1].length === 0 || parts[2].length === 0) {
    return result;
  }
  const owner = parts[0];
  const repo = parts[1];
  const revision = parts[2];
  const filePath = parts.slice(3).join('/');
  result.push('https://fastly.jsdelivr.net/gh/' + owner + '/' + repo + '@' + revision + '/' + filePath);
  result.push('https://gcore.jsdelivr.net/gh/' + owner + '/' + repo + '@' + revision + '/' + filePath);
  return result;
}

const EXPECTED_RULE_SCHEMA: string = 'womh_comic_rules_index_v1';
const EXPECTED_MANIFEST_SCHEMA: string = 'comic_reader_update_manifest_v1';
// The generated zh-Hans index currently contains roughly one thousand audited
// public sources. Rejecting the whole index at 200 made every online update fail.
const MAX_REMOTE_RULES: number = 1200;

interface RemoteRuleIndex {
  schema?: string;
  version?: string;
  updatedAt?: string;
  rules?: ComicSourceRule[];
  compliance?: Record<string, string | boolean | number>;
}

interface ManifestRulesEntry {
  version?: string;
  url?: string;
  language?: LanguageInfo;
  languages?: Record<string, ManifestRulesEntry>;
}

interface ManifestCatalogEntry {
  version?: string;
  url?: string;
  language?: LanguageInfo;
  languages?: Record<string, ManifestCatalogEntry>;
}

interface UpdateManifest {
  schema?: string;
  rules?: ManifestRulesEntry;
  catalog?: ManifestCatalogEntry;
  coverAudit?: ManifestCatalogEntry;
  coverRules?: ManifestCatalogEntry;
}

function isSafeRemoteRuleUrl(url: string): boolean {
  const value = url.trim().toLowerCase();
  return value.startsWith('https://') || value.startsWith('http://127.0.0.1') || value.startsWith('http://localhost');
}

function isTrustedIndex(parsed: RemoteRuleIndex): boolean {
  if (parsed.schema !== EXPECTED_RULE_SCHEMA) {
    return false;
  }
  if (parsed.rules === undefined) {
    return true;
  }
  return parsed.rules.length <= MAX_REMOTE_RULES;
}

function isTrustedManifest(parsed: UpdateManifest): boolean {
  return parsed.schema === EXPECTED_MANIFEST_SCHEMA;
}

export class RemoteRuleService {
  private static async fetchTextWithFallback(url: string, userAgent: string, referer: string,
    readTimeout: number, onProgress?: (received: number, total: number) => void): Promise<string> {
    const candidates = getRemoteUrlCandidates(url);
    let lastError: Error | null = null;
    for (let i = 0; i < candidates.length; i++) {
      try {
        if (onProgress) {
          return await HttpClient.getTextWithProgressTimeout(candidates[i], userAgent, referer, onProgress, readTimeout);
        }
        return await HttpClient.getTextWithTimeout(candidates[i], userAgent, referer, readTimeout);
      } catch (error) {
        lastError = error instanceof Error ? error : new Error(String(error));
      }
    }
    throw lastError === null ? new Error('All remote update endpoints failed') : lastError;
  }

  static async fetchRemoteRules(url: string,
    onProgress?: (received: number, total: number) => void): Promise<ComicSourceRule[]> {
    if (!isSafeRemoteRuleUrl(url)) {
      throw new Error('Remote rule URL must use HTTPS');
    }
    const text = await RemoteRuleService.fetchTextWithFallback(url,
      'Mozilla/5.0 HarmonyOS ComicReader RemoteRules/1.0', 'https://github.com/', 30000);
    const parsed = JSON.parse(text) as RemoteRuleIndex | UpdateManifest;

    if (isTrustedManifest(parsed as UpdateManifest)) {
      const manifest = parsed as UpdateManifest;
      const rulesUrl = manifest.rules?.url;
      if (!rulesUrl) {
        throw new Error('Manifest missing rules URL');
      }
      return RemoteRuleService.fetchRulesFromUrl(rulesUrl, onProgress);
    }

    if (isTrustedIndex(parsed as RemoteRuleIndex)) {
      return RemoteRuleService.extractValidRules(parsed as RemoteRuleIndex);
    }

    throw new Error('Invalid remote rule index or manifest');
  }

  static async fetchRulesFromUrl(rulesUrl: string,
    onProgress?: (received: number, total: number) => void): Promise<ComicSourceRule[]> {
    if (!isSafeRemoteRuleUrl(rulesUrl)) {
      throw new Error('Rules URL must use HTTPS');
    }
    const text = await RemoteRuleService.fetchTextWithFallback(rulesUrl,
      'Mozilla/5.0 HarmonyOS ComicReader RemoteRules/1.0', 'https://github.com/', 60000, onProgress);
    const parsed = JSON.parse(text) as RemoteRuleIndex;
    if (!isTrustedIndex(parsed)) {
      throw new Error('Invalid remote rule index');
    }
    return RemoteRuleService.extractValidRules(parsed);
  }

  static async fetchCatalogUrl(manifestUrl: string): Promise<string> {
    if (!isSafeRemoteRuleUrl(manifestUrl)) {
      throw new Error('Manifest URL must use HTTPS');
    }
    const text = await HttpClient.getText(manifestUrl, 'Mozilla/5.0 HarmonyOS ComicReader Catalog/1.0', 'https://github.com/');
    const manifest = JSON.parse(text) as UpdateManifest;
    if (!isTrustedManifest(manifest) || !manifest.catalog?.url) {
      throw new Error('Invalid manifest or missing catalog URL');
    }
    return manifest.catalog.url;
  }

  static async fetchCoverAccuracyIndex(manifestUrl: string): Promise<CoverAccuracyIndex> {
    if (!isSafeRemoteRuleUrl(manifestUrl)) throw new Error('Manifest URL must use HTTPS');
    const manifestText = await RemoteRuleService.fetchTextWithFallback(manifestUrl,
      'Mozilla/5.0 HarmonyOS ComicReader CoverAudit/1.0', 'https://github.com/', 30000);
    const manifest = JSON.parse(manifestText) as UpdateManifest;
    const url = manifest.coverAudit?.url;
    if (!isTrustedManifest(manifest) || !url || !isSafeRemoteRuleUrl(url)) {
      throw new Error('Invalid manifest or missing cover accuracy URL');
    }
    const text = await RemoteRuleService.fetchTextWithFallback(url,
      'Mozilla/5.0 HarmonyOS ComicReader CoverAudit/1.0', 'https://github.com/', 60000);
    const index = JSON.parse(text) as CoverAccuracyIndex;
    if (index.schema !== 'comic_cover_accuracy_index_v1' || !Array.isArray(index.entries) ||
      index.entries.length > 10000 || index.entries.length !== index.count) {
      throw new Error('Invalid cover accuracy index');
    }
    return index;
  }

  static async fetchCoverDiscoveryRules(manifestUrl: string): Promise<CoverDiscoveryRuleIndex> {
    if (!isSafeRemoteRuleUrl(manifestUrl)) throw new Error('Manifest URL must use HTTPS');
    const manifestText = await RemoteRuleService.fetchTextWithFallback(manifestUrl,
      'Mozilla/5.0 HarmonyOS ComicReader CoverRules/1.0', 'https://github.com/', 30000);
    const manifest = JSON.parse(manifestText) as UpdateManifest;
    const url = manifest.coverRules?.url;
    if (!isTrustedManifest(manifest) || !url || !isSafeRemoteRuleUrl(url)) {
      throw new Error('Invalid manifest or missing cover rules URL');
    }
    const text = await RemoteRuleService.fetchTextWithFallback(url,
      'Mozilla/5.0 HarmonyOS ComicReader CoverRules/1.0', 'https://github.com/', 60000);
    const index = JSON.parse(text) as CoverDiscoveryRuleIndex;
    if (index.schema !== 'comic_cover_discovery_rules_v1' || !Array.isArray(index.rules) ||
      index.rules.length > 200 || index.rules.length !== index.count) {
      throw new Error('Invalid cover discovery rules');
    }
    return index;
  }

  private static extractValidRules(parsed: RemoteRuleIndex): ComicSourceRule[] {
    const remoteRules = parsed.rules === undefined ? [] : parsed.rules;
    const validRules: ComicSourceRule[] = [];
    for (let i = 0; i < remoteRules.length; i++) {
      const rule = remoteRules[i];
      if (isValidPublicRule(rule)) {
        validRules.push(rule);
      }
    }
    return validRules;
  }

  static mergeRules(localRules: ComicSourceRule[], remoteRules: ComicSourceRule[]): ComicSourceRule[] {
    const merged: ComicSourceRule[] = [];
    const remoteLimit = Math.min(remoteRules.length, MAX_REMOTE_RULES);
    for (let i = 0; i < remoteLimit; i++) {
      if (isValidPublicRule(remoteRules[i])) {
        merged.push(remoteRules[i]);
      }
    }
    for (let j = 0; j < localRules.length; j++) {
      const local = localRules[j];
      if (isValidPublicRule(local) && !merged.some((item: ComicSourceRule) => item.id === local.id)) {
        merged.push(local);
      }
    }
    return merged;
  }

  static async fetchFilterWords(baseUrl: string,
    onProgress?: (received: number, total: number) => void): Promise<string> {
    const url = baseUrl.replace('update_manifest.json', 'filter_words.txt');
    return await RemoteRuleService.fetchTextWithFallback(url, SEARCH_UA, '', 30000, onProgress);
  }
}

const SEARCH_UA: string = 'Mozilla/5.0 (Linux; Android 13; Pixel 7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Mobile Safari/537.36';
