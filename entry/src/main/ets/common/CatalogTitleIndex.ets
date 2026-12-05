import { CatalogCategory, CatalogItem } from '../model/ComicModels';

export const CATALOG_TITLE_ROUTE: string = 'online-search://';

export interface CatalogTitleMatch {
  item: CatalogItem;
  categoryName: string;
  key: string;
}

function normalizedTitle(title: string): string {
  return title.toLowerCase().replace(/\s+/g, '');
}

export class CatalogTitleIndex {
  private byTitle: Map<string, CatalogTitleMatch> = new Map<string, CatalogTitleMatch>();
  private byId: Map<string, CatalogItem> = new Map<string, CatalogItem>();
  private all: CatalogTitleMatch[] = [];

  rebuild(categories: CatalogCategory[]): void {
    this.byTitle.clear();
    this.byId.clear();
    this.all = [];
    for (const category of categories) {
      for (const item of category.items) {
        const key = normalizedTitle(item.title);
        if (key.length === 0 || !item.id || this.byId.has(item.id)) continue;
        const entry: CatalogTitleMatch = { item: item, categoryName: category.name, key: key };
        this.byId.set(item.id, item);
        if (!this.byTitle.has(key)) this.byTitle.set(key, entry);
        this.all.push(entry);
      }
    }
  }

  lookupRoute(url: string): CatalogItem | null {
    if (!url.startsWith(CATALOG_TITLE_ROUTE)) return null;
    return this.byId.get(url.substring(CATALOG_TITLE_ROUTE.length)) ?? null;
  }

  find(query: string, limit: number): CatalogTitleMatch[] {
    const key = normalizedTitle(query);
    if (!key || limit <= 0) return [];
    const exact = this.byTitle.get(key);
    const matches: CatalogTitleMatch[] = exact ? [exact] : [];
    if (matches.length >= limit) return matches;
    for (const entry of this.all) {
      if (entry.key !== key && entry.key.includes(key)) matches.push(entry);
      if (matches.length >= limit) break;
    }
    return matches;
  }
}
