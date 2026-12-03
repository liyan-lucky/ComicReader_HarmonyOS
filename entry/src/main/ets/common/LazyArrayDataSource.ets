export class LazyArrayDataSource<T> implements IDataSource {
  private items: T[];
  private listeners: DataChangeListener[] = [];

  constructor(items: T[]) {
    this.items = items;
  }

  totalCount(): number { return this.items.length; }
  getData(index: number): T { return this.items[index]; }

  updateData(items: T[]): void {
    this.items = items;
    for (const listener of this.listeners) listener.onDataReloaded();
  }

  registerDataChangeListener(listener: DataChangeListener): void {
    this.listeners.push(listener);
  }

  unregisterDataChangeListener(listener: DataChangeListener): void {
    const index = this.listeners.indexOf(listener);
    if (index >= 0) this.listeners.splice(index, 1);
  }
}
