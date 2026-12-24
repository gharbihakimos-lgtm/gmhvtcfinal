import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';

class SlideActionButton extends StatefulWidget {
  final VoidCallback onSlideComplete;
  final String text;
  final Color baseColor;
  final Color slideColor;
  final IconData icon;

  const SlideActionButton({
    super.key,
    required this.onSlideComplete,
    required this.text,
    required this.baseColor,
    required this.slideColor,
    required this.icon,
  });

  @override
  State<SlideActionButton> createState() => _SlideActionButtonState();
}

class _SlideActionButtonState extends State<SlideActionButton> {
  double _dragValue = 0;
  final double _height = 64;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final maxWidth = constraints.maxWidth;
        final maxDrag = maxWidth - _height;
        return SizedBox(
          width: maxWidth,
          height: _height,
          child: GestureDetector(
            onTap: kIsWeb ? widget.onSlideComplete : null,
            child: Container(
              decoration: BoxDecoration(
                color: widget.baseColor,
                borderRadius: BorderRadius.circular(_height / 2),
                boxShadow: [
                  BoxShadow(
                    color: widget.baseColor.withAlpha(60),
                    blurRadius: 10,
                    offset: const Offset(0, 4),
                  ),
                ],
              ),
              child: Stack(
                children: [
                  Positioned.fill(
                    child: Padding(
                      padding: EdgeInsets.only(left: _height + 8, right: 20),
                      child: Center(
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            widget.text,
                            maxLines: 1,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 16,
                              fontWeight: FontWeight.w900,
                              letterSpacing: 1,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  Positioned(
                    left: _dragValue,
                    child: GestureDetector(
                      onHorizontalDragUpdate: (details) {
                        setState(() {
                          _dragValue += details.delta.dx;
                          if (_dragValue < 0) _dragValue = 0;
                          if (_dragValue > maxDrag) _dragValue = maxDrag;
                        });
                      },
                      onHorizontalDragEnd: (details) {
                        if (_dragValue > maxDrag * 0.75) {
                          setState(() {
                            _dragValue = maxDrag;
                          });
                          widget.onSlideComplete();
                          // Reset position shortly after triggering the action
                          Future.delayed(const Duration(milliseconds: 300), () {
                            if (mounted) {
                              setState(() {
                                _dragValue = 0;
                              });
                            }
                          });
                        } else {
                          // Animate back to 0
                          setState(() {
                            _dragValue = 0; // Simple snap back
                          });
                        }
                      },
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 100),
                        width: _height,
                        height: _height,
                        decoration: BoxDecoration(
                          color: widget.slideColor,
                          shape: BoxShape.circle,
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withAlpha(40),
                              blurRadius: 4,
                              offset: const Offset(2, 0),
                            ),
                          ],
                        ),
                        child: Icon(widget.icon, color: Colors.white, size: 28),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
