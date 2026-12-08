
def _split_top_level(s: str) -> list[str]:
    """Split on commas that are not inside parentheses."""
    parts, depth, start = [], 0, 0
    for i, ch in enumerate(s):
        if ch == "(":
            depth += 1
        elif ch == ")":
            depth -= 1
        elif ch == "," and depth == 0:
            parts.append(s[start:i])
            start = i + 1
    parts.append(s[start:])
    return [p.strip() for p in parts if p.strip()]

def parse_gres(s):
    """ Parse a slurm gres string: 'name[:type]:count[(S:socket-list)]'

    NB: The stackhpc.openhpc role does not currently support the no_consume flag.

    Returns a list of dicts with name, type, count (all string)
    
    >>> parse_gres("gpu:A30:1")
    [{'name': 'gpu', 'type': 'A30', 'count': '1'}]

    >>> parse_gres("gpu:A30:1(S:0-7)")  # e.g. autodetected with socket info
    [{'name': 'gpu', 'type': 'A30', 'count': '1'}]

    >>> parse_gres("gpu:4")
    [{'name': 'gpu', 'type': '', 'count': '4'}]

    >>> parse_gres("gpu:tesla:1(S:0),test:1")
    [{'name': 'gpu', 'type': 'tesla', 'count': '1'}, {'name': 'test', 'type': '', 'count': '1'}]

    >>> parse_gres("gpu:1080:2")        # type made only of digits
    [{'name': 'gpu', 'type': '1080', 'count': '2'}]

    >>> parse_gres("gpu:a:2(S:0,2),gpu:fake:4") # comma in sockets
    [{'name': 'gpu', 'type': 'a', 'count': '2'}, {'name': 'gpu', 'type': 'fake', 'count': '4'}]

    >>> parse_gres("(null)")            # no gres
    []
    
    """

    gres = (s or "").strip() # handle None
    if not gres or gres == "(null)":
        return []

    entries = []
    for item in _split_top_level(gres):
        if item.endswith(")") and "(" in item:
            item, _ = item[:-1].split("(", 1)

        parts = item.split(":")
        name = parts[0]
        gtype = parts[1] if len(parts) == 3 else ''
        count = parts[-1]
        entries.append(
            dict(name=name, type=gtype, count=count)
        )
    return entries

def to_gres_arg(lst):
    """ Return a string usable for --gres from parse_gres() output
    
    >>> to_gres_arg([{'name': 'gpu', 'type': 'A30', 'count': '1'}])
    'gpu:A30:1'
    >>> to_gres_arg([{'name': 'gpu', 'type': '', 'count': '4'}])
    'gpu:4'
    >>> to_gres_arg([{'name': 'gpu', 'type': 'tesla', 'count': '1'}, {'name': 'test', 'type': '', 'count': '1'}])
    'gpu:tesla:1,test:1'
    """
    
    out = []
    for g in lst:
        name, gtype, count = g["name"], g["type"], g["count"]
        typefrag = "" if gtype == "" else f":{gtype}"
        out.append(f"{name}{typefrag}:{count}")
    return ",".join(out)

class FilterModule(object):

    def filters(self):
        return {
            'parse_gres': parse_gres,
            'to_gres_arg':to_gres_arg,
            }


if __name__ == "__main__":
    import doctest
    doctest.testmod()
