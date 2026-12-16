/// `Map`, the type of JSON objects.
package map

import { Borrow } from "borrow"
@cfg(not(feature = "preserveOrder"))
import {
    SortedMap, SortedMapEntry, SortedMapIntoIter, SortedMapIter, SortedMapIterMut, SortedMapKeys,
    SortedMapOccupiedEntry, SortedMapVacantEntry, SortedMapValues, SortedMapValuesMut
} from "collections"
@cfg(feature = "preserveOrder")
import {
    IndexMap, Entry as IndexMapEntry, IntoIter as IndexMapIntoIter, Iter as IndexMapIter,
    IterMut as IndexMapIterMut, Keys as IndexMapKeys, OccupiedEntry as IndexMapOccupiedEntry,
    VacantEntry as IndexMapVacantEntry, Values as IndexMapValues, ValuesMut as IndexMapValuesMut
} from "indexmap"
import "fmt"
import { Hash, Hasher } from "hash"
import { Extend } from "iter"
import { PhantomData } from "marker"
import { Index, IndexMut } from "ops"
import { Error, MapAccess, Visitor } from "serial/de"
import { SerializeMap } from "serial/ser"
import { Deserialize, Deserializer, Serialize, Serializer } from "serial"

/// A JSON object: keys, which are strings, and their values. Kept in key
/// order by default, or in insertion order with `features preserveOrder`.
public struct Map<K, V> {
    @cfg(not(feature = "preserveOrder"))
    map: SortedMap<K, V>
    @cfg(feature = "preserveOrder")
    map: IndexMap<K, V>
}

@cfg(not(feature = "preserveOrder"))
public type Entry<a, K, V> = SortedMapEntry<a, K, V>
@cfg(not(feature = "preserveOrder"))
public type OccupiedEntry<a, K, V> = SortedMapOccupiedEntry<a, K, V>
@cfg(not(feature = "preserveOrder"))
public type VacantEntry<a, K, V> = SortedMapVacantEntry<a, K, V>
@cfg(not(feature = "preserveOrder"))
public type Iter<a, K, V> = SortedMapIter<a, K, V>
@cfg(not(feature = "preserveOrder"))
public type IterMut<a, K, V> = SortedMapIterMut<a, K, V>
@cfg(not(feature = "preserveOrder"))
public type IntoIter<K, V> = SortedMapIntoIter<K, V>
@cfg(not(feature = "preserveOrder"))
public type Keys<a, K, V> = SortedMapKeys<a, K, V>
@cfg(not(feature = "preserveOrder"))
public type Values<a, K, V> = SortedMapValues<a, K, V>
@cfg(not(feature = "preserveOrder"))
public type ValuesMut<a, K, V> = SortedMapValuesMut<a, K, V>

@cfg(feature = "preserveOrder")
public type Entry<a, K, V> = IndexMapEntry<a, K, V>
@cfg(feature = "preserveOrder")
public type OccupiedEntry<a, K, V> = IndexMapOccupiedEntry<a, K, V>
@cfg(feature = "preserveOrder")
public type VacantEntry<a, K, V> = IndexMapVacantEntry<a, K, V>
@cfg(feature = "preserveOrder")
public type Iter<a, K, V> = IndexMapIter<a, K, V>
@cfg(feature = "preserveOrder")
public type IterMut<a, K, V> = IndexMapIterMut<a, K, V>
@cfg(feature = "preserveOrder")
public type IntoIter<K, V> = IndexMapIntoIter<K, V>
@cfg(feature = "preserveOrder")
public type Keys<a, K, V> = IndexMapKeys<a, K, V>
@cfg(feature = "preserveOrder")
public type Values<a, K, V> = IndexMapValues<a, K, V>
@cfg(feature = "preserveOrder")
public type ValuesMut<a, K, V> = IndexMapValuesMut<a, K, V>

@cfg(not(feature = "preserveOrder"))
implement<K: Ord, V> Map<K, V> {
    public func new() -> Map<K, V> { Map { map: SortedMap.new() } }
    public func withCapacity(capacity: uint) -> Map<K, V> {
        let _ = capacity
        Map.new()
    }
    public func clear(&mut self) { self.map.clear() }
    public func get<a, Q: ?Sized + Ord + Hash>(&a self, key: &Q) -> Option<&a V> where K: Borrow<Q> { self.map.get(key) }
    public func containsKey<Q: ?Sized + Ord + Hash>(&self, key: &Q) -> bool where K: Borrow<Q> { self.map.containsKey(key) }
    public func getMut<a, Q: ?Sized + Ord + Hash>(&a mut self, key: &Q) -> Option<&a mut V> where K: Borrow<Q> { self.map.getMut(key) }
    public func getKeyValue<a, Q: ?Sized + Ord + Hash>(&a self, key: &Q) -> Option<(&a K, &a V)> where K: Borrow<Q> { self.map.getKeyValue(key) }
    public func insert(&mut self, key: K, value: V) -> Option<V> { self.map.insert(key, value) }
    public func remove<Q: ?Sized + Ord + Hash>(&mut self, key: &Q) -> Option<V> where K: Borrow<Q> { self.map.remove(key) }
    public func removeEntry<Q: ?Sized + Ord + Hash>(&mut self, key: &Q) -> Option<(K, V)> where K: Borrow<Q> { self.map.removeEntry(key) }
    public func shiftRemove<Q: ?Sized + Ord + Hash>(&mut self, key: &Q) -> Option<V> where K: Borrow<Q> { self.map.remove(key) }
    public func shiftRemoveEntry<Q: ?Sized + Ord + Hash>(&mut self, key: &Q) -> Option<(K, V)> where K: Borrow<Q> { self.map.removeEntry(key) }
    public func append(&mut self, other: &mut Map<K, V>) { self.map.append(&mut other.map) }
    public func entry<a, S: Into<K>>(&a mut self, key: S) -> Entry<a, K, V> { self.map.entry(key.into()) }
    public func len(&self) -> uint { self.map.len() }
    public func isEmpty(&self) -> bool { self.map.isEmpty() }
    public func iter<a>(&a self) -> Iter<a, K, V> { self.map.iter() }
    public func iterMut<a>(&a mut self) -> IterMut<a, K, V> { self.map.iterMut() }
    public func keys<a>(&a self) -> Keys<a, K, V> { self.map.keys() }
    public func values<a>(&a self) -> Values<a, K, V> { self.map.values() }
    public func valuesMut<a>(&a mut self) -> ValuesMut<a, K, V> { self.map.valuesMut() }
    public func intoValues(self) -> IntoValues<K, V> { IntoValues { iter: self.map.intoIter() } }
    public func retain<F: for<a> FnMut(&a K, &a mut V) -> bool>(&mut self, f: F) { self.map.retain(f) }
    public func sortKeys(&mut self) {}
}

@cfg(feature = "preserveOrder")
implement<K: Ord + Hash, V> Map<K, V> {
    public func new() -> Map<K, V> { Map { map: IndexMap.new() } }
    public func withCapacity(capacity: uint) -> Map<K, V> { Map { map: IndexMap.withCapacity(capacity) } }
    public func clear(&mut self) { self.map.clear() }
    public func get<a, Q: ?Sized + Ord + Hash>(&a self, key: &Q) -> Option<&a V> where K: Borrow<Q> { self.map.get(key) }
    public func containsKey<Q: ?Sized + Ord + Hash>(&self, key: &Q) -> bool where K: Borrow<Q> { self.map.containsKey(key) }
    public func getMut<a, Q: ?Sized + Ord + Hash>(&a mut self, key: &Q) -> Option<&a mut V> where K: Borrow<Q> { self.map.getMut(key) }
    public func getKeyValue<a, Q: ?Sized + Ord + Hash>(&a self, key: &Q) -> Option<(&a K, &a V)> where K: Borrow<Q> { self.map.getKeyValue(key) }
    public func insert(&mut self, key: K, value: V) -> Option<V> { self.map.insert(key, value) }
    public func remove<Q: ?Sized + Ord + Hash>(&mut self, key: &Q) -> Option<V> where K: Borrow<Q> { self.map.swapRemove(key) }
    public func removeEntry<Q: ?Sized + Ord + Hash>(&mut self, key: &Q) -> Option<(K, V)> where K: Borrow<Q> { self.map.swapRemoveEntry(key) }
    public func shiftRemove<Q: ?Sized + Ord + Hash>(&mut self, key: &Q) -> Option<V> where K: Borrow<Q> { self.map.shiftRemove(key) }
    public func shiftRemoveEntry<Q: ?Sized + Ord + Hash>(&mut self, key: &Q) -> Option<(K, V)> where K: Borrow<Q> { self.map.shiftRemoveEntry(key) }
    public func append(&mut self, other: &mut Map<K, V>) { self.map.append(&mut other.map) }
    public func entry<a, S: Into<K>>(&a mut self, key: S) -> Entry<a, K, V> { self.map.entry(key.into()) }
    public func len(&self) -> uint { self.map.len() }
    public func isEmpty(&self) -> bool { self.map.isEmpty() }
    public func iter<a>(&a self) -> Iter<a, K, V> { self.map.iter() }
    public func iterMut<a>(&a mut self) -> IterMut<a, K, V> { self.map.iterMut() }
    public func keys<a>(&a self) -> Keys<a, K, V> { self.map.keys() }
    public func values<a>(&a self) -> Values<a, K, V> { self.map.values() }
    public func valuesMut<a>(&a mut self) -> ValuesMut<a, K, V> { self.map.valuesMut() }
    public func intoValues(self) -> IntoValues<K, V> { IntoValues { iter: self.map.intoIter() } }
    public func retain<F: for<a> FnMut(&a K, &a mut V) -> bool>(&mut self, f: F) { self.map.retain(f) }
    public func sortKeys(&mut self) { self.map.sortKeys() }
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

@cfg(not(feature = "preserveOrder"))
implement<K: Ord, V> Default for Map<K, V> {
    func default() -> Map<K, V> { Map.new() }
}

@cfg(feature = "preserveOrder")
implement<K: Ord + Hash, V> Default for Map<K, V> {
    func default() -> Map<K, V> { Map.new() }
}

implement<K: Clone, V: Clone> Clone for Map<K, V> {
    func clone(&self) -> Map<K, V> { Map { map: self.map.clone() } }
}

@cfg(not(feature = "preserveOrder"))
implement<K: PartialEq, V: PartialEq> PartialEq for Map<K, V> {
    func eq(&self, other: &Map<K, V>) -> bool { self.map == other.map }
}

@cfg(feature = "preserveOrder")
implement<K: Eq + Hash, V: PartialEq> PartialEq for Map<K, V> {
    func eq(&self, other: &Map<K, V>) -> bool { self.map == other.map }
}

@cfg(not(feature = "preserveOrder"))
implement<K: Eq, V: Eq> Eq for Map<K, V> {}

@cfg(feature = "preserveOrder")
implement<K: Eq + Hash, V: Eq> Eq for Map<K, V> {}

implement<K: Hash, V: Hash> Hash for Map<K, V> {
    func hash<H: Hasher>(&self, state: &mut H) { self.map.hash(state) }
}

implement<K: fmt.Debug, V: fmt.Debug> fmt.Debug for Map<K, V> {
    func fmt(&self, f: &mut fmt.Formatter) -> fmt.Result { self.map.fmt(f) }
}

@cfg(not(feature = "preserveOrder"))
implement<a, K: Ord + Borrow<Q>, Q: ?Sized + Ord + Hash, V> Index<&a Q> for Map<K, V> {
    type Output = V
    func index(&self, key: &a Q) -> &V { self.map.get(key).expect("no entry found for key") }
}

@cfg(not(feature = "preserveOrder"))
implement<a, K: Ord + Borrow<Q>, Q: ?Sized + Ord + Hash, V> IndexMut<&a Q> for Map<K, V> {
    func indexMut(&mut self, key: &a Q) -> &mut V { self.map.getMut(key).expect("no entry found for key") }
}

@cfg(feature = "preserveOrder")
implement<a, K: Ord + Hash + Borrow<Q>, Q: ?Sized + Ord + Hash, V> Index<&a Q> for Map<K, V> {
    type Output = V
    func index(&self, key: &a Q) -> &V { self.map.get(key).expect("no entry found for key") }
}

@cfg(feature = "preserveOrder")
implement<a, K: Ord + Hash + Borrow<Q>, Q: ?Sized + Ord + Hash, V> IndexMut<&a Q> for Map<K, V> {
    func indexMut(&mut self, key: &a Q) -> &mut V { self.map.getMut(key).expect("no entry found for key") }
}

@cfg(not(feature = "preserveOrder"))
implement<K: Ord, V> FromIterator<(K, V)> for Map<K, V> {
    func fromIter<I: IntoIterator<Item = (K, V)>>(iter: I) -> Map<K, V> { Map { map: iter.intoIter().collect() } }
}

@cfg(feature = "preserveOrder")
implement<K: Ord + Hash, V> FromIterator<(K, V)> for Map<K, V> {
    func fromIter<I: IntoIterator<Item = (K, V)>>(iter: I) -> Map<K, V> { Map { map: iter.intoIter().collect() } }
}

@cfg(not(feature = "preserveOrder"))
implement<K: Ord, V> Extend<(K, V)> for Map<K, V> {
    func extend<I: IntoIterator<Item = (K, V)>>(&mut self, iter: I) { self.map.extend(iter) }
}

@cfg(feature = "preserveOrder")
implement<K: Ord + Hash, V> Extend<(K, V)> for Map<K, V> {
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

@cfg(not(feature = "preserveOrder"))
implement<de, K: Deserialize<de> + Ord, V: Deserialize<de>> Visitor<de> for MapVisitor<K, V> {
    type Value = Map<K, V>
    func expecting(&self, f: &mut fmt.Formatter) -> fmt.Result { f.writeStr("a map") }
    func visitUnit<E: Error>(self) -> Result<Map<K, V>, E> { Ok(Map.new()) }
    func visitMap<A: MapAccess<de>>(self, map: A) -> Result<Map<K, V>, A.Error> { readEntries(map) }
}

@cfg(feature = "preserveOrder")
implement<de, K: Deserialize<de> + Ord + Hash, V: Deserialize<de>> Visitor<de> for MapVisitor<K, V> {
    type Value = Map<K, V>
    func expecting(&self, f: &mut fmt.Formatter) -> fmt.Result { f.writeStr("a map") }
    func visitUnit<E: Error>(self) -> Result<Map<K, V>, E> { Ok(Map.new()) }
    func visitMap<A: MapAccess<de>>(self, map: A) -> Result<Map<K, V>, A.Error> { readEntries(map) }
}

@cfg(not(feature = "preserveOrder"))
internal func readEntries<de, K: Deserialize<de> + Ord, V: Deserialize<de>, A: MapAccess<de>>(map: A) -> Result<Map<K, V>, A.Error> {
    var map = map
    var entries: Vec<(K, V)> = Vec.new()
    while let Some(entry) = map.nextEntry()? {
        entries.push(entry)
    }
    Ok(entries.intoIter().collect())
}

@cfg(feature = "preserveOrder")
internal func readEntries<de, K: Deserialize<de> + Ord + Hash, V: Deserialize<de>, A: MapAccess<de>>(map: A) -> Result<Map<K, V>, A.Error> {
    var map = map
    var out = Map.new()
    while let Some((k, v)) = map.nextEntry()? {
        out.insert(k, v)
    }
    Ok(out)
}

@cfg(not(feature = "preserveOrder"))
implement<de, K: Deserialize<de> + Ord, V: Deserialize<de>> Deserialize<de> for Map<K, V> {
    func deserialize<D: Deserializer<de>>(deserializer: D) -> Result<Map<K, V>, D.Error> {
        deserializer.deserializeMap(MapVisitor { marker: PhantomData })
    }
}

@cfg(feature = "preserveOrder")
implement<de, K: Deserialize<de> + Ord + Hash, V: Deserialize<de>> Deserialize<de> for Map<K, V> {
    func deserialize<D: Deserializer<de>>(deserializer: D) -> Result<Map<K, V>, D.Error> {
        deserializer.deserializeMap(MapVisitor { marker: PhantomData })
    }
}
