-- One semantic registry for all locally implemented actions. The bridge mirrors this whitelist.
return {
 follow={kind='player',description='Follow the speaker; walks to them.'},
 wait={kind='location',description='Stay at a known clear location.'},
 fetch={kind='item',description='Fetch one specifically permitted container item and deliver it.'},
 move={kind='location',description='Walk to a known location and finish on arrival.'},
 guard={kind='location',description='Hold a known position; fight only through normal self-defense.'},
 patrol={kind='route',description='Walk repeatedly between two explicitly marked patrol points.'},
 pickup={kind='ground',description='Pick up a specifically observed ground item and keep it.'},
 deliver={kind='cargo',description='Hand an identified item already carried to the speaker.'},
 rest={kind='self',description='Rest in place for one game hour while safe.'},
 cancel={kind='none',description='Cancel custom tasks, without deleting carried items.'},
}
