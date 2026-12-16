/// `Map`, the type of JSON objects.
package map

import { Borrow } from "borrow"
import {
    SortedMap, SortedMapEntry, SortedMapIntoIter, SortedMapIter, SortedMapIterMut, SortedMapKeys,
    SortedMapOccupiedEntry, SortedMapVacantEntry, SortedMapValues, SortedMapValuesMut
} from "collections"
import "fmt"
import { Hash, Hasher } from "hash"
import { Extend } from "iter"
import { PhantomData } from "marker"
import { Index, IndexMut } from "ops"
import { Error, MapAccess, Visitor } from "serial/de"
import { SerializeMap } from "serial/ser"
import { Deserialize, Deserializer, Serialize, Serializer } from "serial"

/// A JSON object: keys, which are strings, and their values. They're kept in
/// the order of the keys.
///
/// ```vertex
/// var map = Map.new()
/// map.insert("answer".toString(), Value.from(42))
/// map["answer"]
/// ```
public struct Map<K, V> {
    map: SortedMap<K, V>
}

/// An entry that may or may not be there, from `Map.entry`.
public type Entry<a, K, V> = SortedMapEntry<a, K, V>
/// An entry that's there.
public type OccupiedEntry<a, K, V> = SortedMapOccupiedEntry<a, K, V>
/// A key that's not there yet.
public type VacantEntry<a, K, V> = SortedMapVacantEntry<a, K, V>
/// `Map.iter`'s iterator.
public type Iter<a, K, V> = SortedMapIter<a, K, V>
/// `Map.iterMut`'s iterator.
public type IterMut<a, K, V> = SortedMapIterMut<a, K, V>
/// `Map.intoIter`'s iterator.
public type IntoIter<K, V> = SortedMapIntoIter<K, V>
/// `Map.keys`'s iterator.
public type Keys<a, K, V> = SortedMapKeys<a, K, V>
/// `Map.values`'s iterator.
public type Values<a, K, V> = SortedMapValues<a, K, V>
/// `Map.valuesMut`'s iterator.
public type ValuesMut<a, K, V> = SortedMapValuesMut<a, K, V>

implement<K: Ord, V> Map<K, V> {
    /// An empty map.
    public func new() -> Map<K, V> { Map { map: SortedMap.new() } }

    /// An empty map. The capacity is a hint, which sorted maps don't use.
    public func withCapacity(capacity: uint) -> Map<K, V> {
        let _ = capacity
        Map.new()
    }

    /// Removes every entry.
    public func clear(&mut self) { self.map.clear() }

    /// The value of `key`.
    public func get<a, Q: ?Sized + Ord + Hash>(&a self, key: &Q) -> Option<&a V> where K: Borrow<Q> { self.map.get(key) }

    /// Whether `key` is there.
    public func containsKey<Q: ?Sized + Ord + Hash>(&self, key: &Q) -> bool where K: Borrow<Q> { self.map.containsKey(key) }

    /// The value of `key`, to change.
    public func getMut<a, Q: ?Sized + Ord + Hash>(&a mut self, key: &Q) -> Option<&a mut V> where K: Borrow<Q> { self.map.getMut(key) }

    /// The entry of `key`.
    public func getKeyValue<a, Q: ?Sized + Ord + Hash>(&a self, key: &Q) -> Option<(&a K, &a V)> where K: Borrow<Q> { self.map.getKeyValue(key) }

    /// Sets the value of `key`, and gives back the one it had.
    public func insert(&mut self, key: K, value: V) -> Option<V> { self.map.insert(key, value) }

    /// Removes `key`, and gives back the value it had.
    public func remove<Q: ?Sized + Ord + Hash>(&mut self, key: &Q) -> Option<V> where K: Borrow<Q> { self.map.remove(key) }

    /// Removes `key`, and gives back its entry.
    public func removeEntry<Q: ?Sized + Ord + Hash>(&mut self, key: &Q) -> Option<(K, V)> where K: Borrow<Q> { self.map.removeEntry(key) }

    /// Moves every entry of `other` into this map.
    public func append(&mut self, other: &mut Map<K, V>) { self.map.append(&mut other.map) }

    /// The entry of `key`, to fill in or change in place.
    public func entry<a, S: Into<K>>(&a mut self, key: S) -> Entry<a, K, V> { self.map.entry(key.into()) }

    /// How many entries there are.
    public func len(&self) -> uint { self.map.len() }

    /// Whether there are no entries.
    public func isEmpty(&self) -> bool { self.map.isEmpty() }

    public func iter<a>(&a self) -> Iter<a, K, V> { self.map.iter() }
    public func iterMut<a>(&a mut self) -> IterMut<a, K, V> { self.map.iterMut() }
    public func keys<a>(&a self) -> Keys<a, K, V> { self.map.keys() }
    public func values<a>(&a self) -> Values<a, K, V> { self.map.values() }
    public func valuesMut<a>(&a mut self) -> ValuesMut<a, K, V> { self.map.valuesMut() }

    /// The values, without their keys.
    public func intoValues(self) -> IntoValues<K, V> { IntoValues { iter: self.map.intoIter() } }

    /// Keeps only the entries that `f` says to.
    public func retain<F: for<a> FnMut(&a K, &a mut V) -> bool>(&mut self, f: F) { self.map.retain(f) }

    /// Sorts the entries by key, as they are already.
    public func sortKeys(&mut self) {}
}

/// `Map.intoValues`'s iterator.
public struct IntoValues<K, V> {
    iter: IntoIter<K, V>
}

implement<K, V> Iterator for IntoValues<K, V> {
    type Item = V
    func next(&mut self) -> Option<V> { self.iter.next().map(func(e) { e.1 }) }
    func sizeHint(&self) -> (uint, Option<uint>) { self.iter.sizeHint() }
}

implement<K: Ord, V> Default for Map<K, V> {
    func default() -> Map<K, V> { Map.new() }
}

implement<K: Clone, V: Clone> Clone for Map<K, V> {
    func clone(&self) -> Map<K, V> { Map { map: self.map.clone() } }
}

implement<K: PartialEq, V: PartialEq> PartialEq for Map<K, V> {
    func eq(&self, other: &Map<K, V>) -> bool { self.map == other.map }
}

implement<K: Eq, V: Eq> Eq for Map<K, V> {}

implement<K: Hash, V: Hash> Hash for Map<K, V> {
    func hash<H: Hasher>(&self, state: &mut H) { self.map.hash(state) }
}

implement<K: fmt.Debug, V: fmt.Debug> fmt.Debug for Map<K, V> {
    func fmt(&self, f: &mut fmt.Formatter) -> fmt.Result { self.map.fmt(f) }
}

/// The value of a key that's known to be there. Panics if it isn't; `get`
/// doesn't.
implement<a, K: Ord + Borrow<Q>, Q: ?Sized + Ord + Hash, V> Index<&a Q> for Map<K, V> {
    type Output = V
    func index(&self, key: &a Q) -> &V { self.map.get(key).expect("no entry found for key") }
}

implement<a, K: Ord + Borrow<Q>, Q: ?Sized + Ord + Hash, V> IndexMut<&a Q> for Map<K, V> {
    func indexMut(&mut self, key: &a Q) -> &mut V { self.map.getMut(key).expect("no entry found for key") }
}

implement<K: Ord, V> FromIterator<(K, V)> for Map<K, V> {
    func fromIter<I: IntoIterator<Item = (K, V)>>(iter: I) -> Map<K, V> { Map { map: iter.intoIter().collect() } }
}


implement<K: Ord, V> Extend<(K, V)> for Map<K, V> {
    func extend<I: IntoIterator<Item = (K, V)>>(&mut self, iter: I) { self.map.extend(iter) }
}

implement<K, V> IntoIterator for Map<K, V> {
    type Item = (K, V)
    type IntoIter = IntoIter<K, V>
    func intoIter(self) -> IntoIter<K, V> { self.map.intoIter() }
}

implement<a, K, V> IntoIterator for &a Map<K, V> {
    type Item = (&a K, &a V)
    type IntoIter = Iter<a, K, V>
    func intoIter(self) -> Iter<a, K, V> { self.map.iter() }
}

implement<a, K, V> IntoIterator for &a mut Map<K, V> {
    type Item = (&a K, &a mut V)
    type IntoIter = IterMut<a, K, V>
    func intoIter(self) -> IterMut<a, K, V> { self.map.iterMut() }
}

implement<K: Serialize, V: Serialize> Serialize for Map<K, V> {
    func serialize<S: Serializer>(&self, serializer: S) -> Result<S.Ok, S.Error> {
        var map = serializer.serializeMap(Some(self.map.len()))?
        for (key, value) in &self.map {
            map.serializeEntry(key, value)?
        }
        map.end()
    }
}

struct MapVisitor<K, V> {
    marker: PhantomData<Map<K, V>>
}

implement<de, K: Deserialize<de> + Ord, V: Deserialize<de>> Visitor<de> for MapVisitor<K, V> {
    type Value = Map<K, V>
    func expecting(&self, f: &mut fmt.Formatter) -> fmt.Result { f.writeStr("a map") }
    func visitUnit<E: Error>(self) -> Result<Map<K, V>, E> { Ok(Map.new()) }
    func visitMap<A: MapAccess<de>>(self, map: A) -> Result<Map<K, V>, A.Error> { readEntries(map) }
}

/// Reads every entry, then sorts them once. For a key that's there twice,
/// the last value wins.
internal func readEntries<de, K: Deserialize<de> + Ord, V: Deserialize<de>, A: MapAccess<de>>(map: A) -> Result<Map<K, V>, A.Error> {
    var map = map
    var entries: Vec<(K, V)> = Vec.new()
    while let Some(entry) = map.nextEntry()? {
        entries.push(entry)
    }
    Ok(entries.intoIter().collect())
}

implement<de, K: Deserialize<de> + Ord, V: Deserialize<de>> Deserialize<de> for Map<K, V> {
    func deserialize<D: Deserializer<de>>(deserializer: D) -> Result<Map<K, V>, D.Error> {
        deserializer.deserializeMap(MapVisitor { marker: PhantomData })
    }
}
